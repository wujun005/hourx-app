import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/routes/app_routes.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/core/ui/app_feedback.dart';
import 'package:hourx_app/core/ui/links.dart';
import 'package:hourx_app/core/widgets/hourx_widgets.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/features/address/address_book.dart';
import 'package:hourx_app/features/booking/booking_policy_panel.dart';
import 'package:hourx_app/features/booking/booking_store.dart';
import 'package:hourx_app/features/booking/visit_flow.dart';
import 'package:hourx_app/features/commerce/checkout.dart';
import 'package:hourx_app/features/commerce/zero_price.dart';
import 'package:hourx_app/features/commerce/booking_summary.dart';
import 'package:hourx_app/features/orders/order_repository.dart';
import 'package:hourx_app/features/orders/orders_page.dart';

class ReviewPage extends StatefulWidget {
  const ReviewPage({super.key});
  @override
  State<ReviewPage> createState() => _ReviewPageState();
}

class _ReviewPageState extends State<ReviewPage> {
  @override
  Widget build(BuildContext context) {
    final flow = Get.find<VisitFlow>();
    final book = Get.find<AddressBook>();
    if (!flow.ready) return const MissingScaffold();
    return Scaffold(
      backgroundColor: AppColors.paper,
      appBar: AppBar(
        centerTitle: true,
        backgroundColor: AppColors.paper,
        title: Text(
          'flow.reviewTitle'.tr,
          style: AppText.label.copyWith(fontSize: 16),
        ),
      ),
      body: Obx(() {
        book.selectedId.value;
        book.pinId.value;
        final day = flow.day.value;
        final slot = flow.slot.value ?? '';
        final free = flow.quotedTotal.value == 0;
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            Text(flow.title, style: AppText.screen.copyWith(fontSize: 24)),
            const SizedBox(height: 6),
            Text('${_day(day)} · $slot', style: AppText.body),
            Text('flow.dubaiTime'.tr, style: AppText.body),
            const SizedBox(height: 16),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(
                Icons.location_on_outlined,
                color: AppColors.ink,
              ),
              title: Text(book.displayTitle(), style: AppText.label),
              subtitle: Text(book.displayLine(), style: AppText.body),
              trailing: TextButton(
                onPressed: () => Get.toNamed(AppRoutes.addresses),
                child: Text('flow.edit'.tr),
              ),
            ),
            const Divider(),
            if (free)
              ZeroPriceTotal(
                label: 'summary.totalInclTax'.tr,
                original: flow.quotedOriginalTotal.value,
              )
            else ...[
              Text(
                'bookings.payment'.tr,
                style: AppText.label.copyWith(fontSize: 16),
              ),
              const SizedBox(height: 8),
              Text(
                flow.usesLiveProduct ? 'flow.payLive'.tr : 'flow.payNote'.tr,
                style: AppText.body,
              ),
              const SizedBox(height: 18),
              _line('flow.service'.tr, formatAed(flow.subtotal)),
              _line('flow.vat'.tr, formatAed(flow.vat)),
              _line('flow.total'.tr, formatAed(flow.total)),
            ],
            const SizedBox(height: 12),
            Text('flow.policy'.tr, style: AppText.label),
            const SizedBox(height: 6),
            Text(
              free ? 'receipt.freePolicy'.tr : 'receipt.policySummary'.tr,
              style: AppText.body,
            ),
            TextButton.icon(
              style: TextButton.styleFrom(
                alignment: AlignmentDirectional.centerStart,
                padding: EdgeInsets.zero,
              ),
              onPressed: openBookingPolicy,
              icon: const Icon(Icons.open_in_new, size: 16),
              label: Text('summary.readPolicy'.tr),
            ),
            const SizedBox(height: 12),
            HourxButton(
              label: free
                  ? 'confirm.title'.tr
                  : '${'flow.confirm'.tr} · ${formatAed(flow.total)}',
              busy: flow.submitting.value,
              onPressed: flow.submitting.value ? null : () => _save(flow, book),
            ),
          ],
        );
      }),
    );
  }

  Future<void> _save(VisitFlow flow, AddressBook book) async {
    if (flow.submitting.value) return;
    final slot = flow.slot.value;
    if (slot == null) {
      showToast('flow.needSlot'.tr);
      return;
    }
    flow.submitting.value = true;
    try {
      if (flow.usesLiveProduct) {
        await _placeLive(flow);
        return;
      }
      final agreed = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.white,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        builder: (context) => const _ReviewPolicySheet(),
      );
      if (agreed != true || !mounted) return;
      final id = DateTime.now().millisecondsSinceEpoch.toString();
      await Get.find<BookingStore>().add(
        BookingDraft(
          id: id,
          title: flow.title,
          priceAed: flow.subtotal.round(),
          totalAed: flow.total.toDouble(),
          day: flow.day.value,
          slot: slot,
          address: '${book.displayTitle()} · ${book.displayLine()}',
          contact: book.selected?.phone ?? '',
          note: flow.homeKind.value,
          serviceId: flow.service?.id ?? flow.package?.id ?? '',
        ),
      );
      await refreshOrders();
      if (mounted) Get.offNamed(AppRoutes.confirmed, arguments: id);
    } on ApiException catch (error) {
      if (mounted) showToast(error.message);
    } catch (_) {
      if (mounted) showToast('flow.placeFailed'.tr);
    } finally {
      flow.submitting.value = false;
    }
  }

  Future<void> _placeLive(VisitFlow flow) async {
    if (!await flow.ensureQuote() || !flow.hasAvailableSlot || !mounted) {
      showToast('flow.placeFailed'.tr);
      return;
    }
    final payload = flow.skuPayload();
    final range = flow.timeRange.value;
    final service = flow.service;
    if (payload == null || range == null || service == null) {
      showToast('flow.placeFailed'.tr);
      return;
    }
    Get.offNamed(
      AppRoutes.confirm,
      arguments: CheckoutDraft(
        mode: 'book',
        title: flow.title,
        spuId: service.id,
        skuDetail: payload,
        imageUrl: flow.product?.images.firstOrNull ?? service.imageUrl,
        subtotal: flow.subtotal,
        tax: flow.vat,
        total: flow.total,
        originalSubtotal: flow.quotedOriginalSubtotal.value,
        originalTotal: flow.quotedOriginalTotal.value,
        selections: describeBookingSelection(flow),
        scopeHtml: flow.product?.contentHtml ?? '',
        noticeHtml: flow.product?.noticeHtml ?? '',
        serviceDay: flow.day.value,
        timeRange: range,
      ),
    );
  }
}

class _ReviewPolicySheet extends StatefulWidget {
  const _ReviewPolicySheet();

  @override
  State<_ReviewPolicySheet> createState() => _ReviewPolicySheetState();
}

class _ReviewPolicySheetState extends State<_ReviewPolicySheet> {
  var _agreed = false;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.9,
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            BookingPolicyPanel(
              agreed: _agreed,
              onAgreed: (value) => setState(() => _agreed = value),
              showSummary: false,
              continueLabel: 'flow.confirm'.tr,
              onContinue: () => Navigator.pop(context, true),
            ),
          ],
        ),
      ),
    ),
  );
}

Widget _line(String label, String value) {
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: HourxAmountRow(
      label: label,
      amount: value,
      labelStyle: AppText.body.copyWith(color: AppColors.ink),
    ),
  );
}

String _day(DateTime day) {
  const weeks = [
    'book.mon',
    'book.tue',
    'book.wed',
    'book.thu',
    'book.fri',
    'book.sat',
    'book.sun',
  ];
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final week = weeks[day.weekday - 1].tr;
  if (Get.locale?.languageCode == 'zh') {
    return '${day.month}月${day.day}日 $week';
  }
  return '$week, ${day.day} ${months[day.month - 1]}';
}
