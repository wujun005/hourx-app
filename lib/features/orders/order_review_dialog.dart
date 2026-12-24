import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/orders/order_repository.dart';

class OrderReviewDialog extends StatefulWidget {
  const OrderReviewDialog({required this.orderNo, this.serviceName, super.key});

  final String orderNo;
  final String? serviceName;

  @override
  State<OrderReviewDialog> createState() => _OrderReviewDialogState();
}

class _OrderReviewDialogState extends State<OrderReviewDialog> {
  final _comment = TextEditingController();
  final _tags = <String>{};
  late final AuthController _auth;
  late final Session? _owner;
  late final int _revision;
  Worker? _sessionWorker;
  var _rating = 0;
  var _submitting = false;
  String? _error;

  bool get _current =>
      _auth.isLoggedIn &&
      _auth.revision == _revision &&
      identical(_auth.session.value, _owner);

  bool get _valid =>
      _rating > 0 && (_tags.isNotEmpty || _comment.text.trim().isNotEmpty);

  @override
  void initState() {
    super.initState();
    _auth = Get.find<AuthController>();
    _owner = _auth.session.value;
    _revision = _auth.revision;
    _sessionWorker = ever(_auth.session, (_) {
      if (_current) return;
      scheduleMicrotask(() {
        if (mounted && !_current) Navigator.of(context).pop(false);
      });
    });
  }

  @override
  void dispose() {
    _sessionWorker?.dispose();
    _comment.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting || !_valid || !_current) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    final content = [
      _tags.map((key) => key.tr).join(', '),
      _comment.text.trim(),
    ].where((part) => part.isNotEmpty).join(' — ');
    try {
      await Get.find<OrderRepository>().review(
        orderNo: widget.orderNo,
        rating: _rating,
        content: content,
      );
      if (mounted && _current) Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted && _current) {
        setState(
          () => _error = error is ApiException
              ? error.message
              : 'review.failed'.tr,
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_submitting,
    child: AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      scrollable: true,
      title: Text('orders.review'.tr),
      content: SizedBox(
        width: double.maxFinite,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.serviceName case final name?) ...[
              Text(name, style: AppText.label),
              Text(widget.orderNo, style: AppText.body),
              const SizedBox(height: 12),
            ],
            Text('review.chooseRating'.tr, style: AppText.body),
            Row(
              children: [
                for (var star = 1; star <= 5; star++)
                  Expanded(
                    child: IconButton(
                      padding: EdgeInsets.zero,
                      key: ValueKey('review-rating-$star'),
                      tooltip: 'review.stars'.trParams({'count': '$star'}),
                      onPressed: _submitting
                          ? null
                          : () => setState(() => _rating = star),
                      icon: Icon(
                        star <= _rating ? Icons.star : Icons.star_border,
                        color: star <= _rating
                            ? AppColors.sandInk
                            : AppColors.mist,
                        size: 30,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final key in const [
                  'review.onTime',
                  'review.professional',
                  'review.communication',
                  'review.careful',
                  'review.value',
                ])
                  FilterChip(
                    label: Text(key.tr, textAlign: TextAlign.center),
                    showCheckmark: false,
                    selectedColor: AppColors.ink,
                    labelStyle: AppText.label.copyWith(
                      color: _tags.contains(key)
                          ? AppColors.paper
                          : AppColors.ink,
                    ),
                    selected: _tags.contains(key),
                    onSelected: _submitting
                        ? null
                        : (selected) => setState(() {
                            selected ? _tags.add(key) : _tags.remove(key);
                          }),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _comment,
              enabled: !_submitting,
              maxLength: 500,
              minLines: 2,
              maxLines: 4,
              decoration: InputDecoration(
                labelText: 'orders.comment'.tr,
                alignLabelWithHint: true,
              ),
              onChanged: (_) => setState(() {}),
            ),
            if (_error != null)
              Text(
                _error!,
                style: AppText.body.copyWith(color: AppColors.danger),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.pop(context, false),
          child: Text('addr.cancel'.tr),
        ),
        TextButton(
          style: TextButton.styleFrom(
            backgroundColor: _submitting || _valid
                ? AppColors.ink
                : AppColors.line,
            foregroundColor: AppColors.paper,
            disabledForegroundColor: AppColors.mist,
          ),
          onPressed: _submitting || !_valid ? null : _submit,
          child: _submitting
              ? const SizedBox(
                  height: 18,
                  width: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppColors.paper,
                  ),
                )
              : Text('orders.review'.tr, textAlign: TextAlign.center),
        ),
      ],
    ),
  );
}
