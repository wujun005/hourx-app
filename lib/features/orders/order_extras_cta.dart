import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/routes/app_routes.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/features/orders/order_repository.dart';

/// A full-width action, separated from secondary booking-management buttons.
class OrderExtrasCta extends StatefulWidget {
  const OrderExtrasCta({super.key, required this.order, this.onChanged});
  final RemoteOrder order;
  final FutureOr<void> Function()? onChanged;

  @override
  State<OrderExtrasCta> createState() => _OrderExtrasCtaState();
}

class _OrderExtrasCtaState extends State<OrderExtrasCta> {
  var _opening = false;

  Future<void> _open() async {
    if (_opening || !widget.order.canAddExtras) return;
    setState(() => _opening = true);
    try {
      final changed = await Get.toNamed(
        AppRoutes.orderAddons,
        arguments: widget.order,
      );
      if (changed == true && mounted) await widget.onChanged?.call();
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.order.canAddExtras) return const SizedBox.shrink();
    return Semantics(
      button: true,
      label: 'extras.title'.tr,
      child: Material(
        color: const Color(0xFFEEFAF4),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(13),
          side: const BorderSide(color: Color(0xFF9FD3BF)),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: _opening ? null : _open,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: const Color(0xFFDDF4EA),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: const Icon(
                    Icons.shopping_bag_outlined,
                    color: AppColors.mintInk,
                    size: 23,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'extras.title'.tr,
                        style: AppText.label.copyWith(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        'extras.ctaBody'.tr,
                        style: AppText.body.copyWith(
                          fontSize: 11,
                          color: const Color(0xFF59746A),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Container(
                  width: 28,
                  height: 28,
                  decoration: const BoxDecoration(
                    color: AppColors.ink,
                    shape: BoxShape.circle,
                  ),
                  child: _opening
                      ? const Padding(
                          padding: EdgeInsets.all(6),
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(
                          Icons.arrow_forward,
                          color: Colors.white,
                          size: 17,
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
