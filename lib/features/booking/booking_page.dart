import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/routes/app_routes.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/core/ui/links.dart';
import 'package:hourx_app/core/widgets/hourx_widgets.dart';
import 'package:hourx_app/features/address/address_book.dart';
import 'package:hourx_app/features/booking/visit_flow.dart';
import 'package:hourx_app/features/booking/confirmation_rules.dart';
import 'package:hourx_app/features/commerce/zero_price.dart';
import 'package:hourx_app/features/orders/order_repository.dart';

class BookingBinding extends Bindings {
  @override
  void dependencies() {}
}

class BookingPage extends StatelessWidget {
  const BookingPage({super.key});

  @override
  Widget build(BuildContext context) {
    final flow = Get.find<VisitFlow>();
    if (!flow.ready) return const MissingScaffold();
    final book = Get.find<AddressBook>();
    return Scaffold(
      backgroundColor: AppColors.paper,
      appBar: AppBar(
        centerTitle: true,
        backgroundColor: AppColors.paper,
        title: Text(
          'flow.plan'.tr,
          style: AppText.label.copyWith(fontSize: 16),
        ),
      ),
      body: Obx(() {
        book.selectedId.value;
        book.pinId.value;
        final selected = flow.day.value;
        final week = flow.weekStart.value;
        final chosen = flow.slot.value;
        flow.slots.length;
        flow.slotsLoading.value;
        flow.quotedTotal.value;
        final live = flow.usesLiveProduct;
        final slots = live ? flow.slots.toList() : visitSlots;
        return Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                children: [
                  _Steps(active: 1),
                  const SizedBox(height: 16),
                  _ServiceStrip(
                    title: flow.title,
                    imageUrl: flow.product?.images.isNotEmpty == true
                        ? flow.product!.images.first
                        : flow.service?.imageUrl ?? flow.package?.imageUrl,
                  ),
                  const SizedBox(height: 12),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(
                      Icons.location_on_outlined,
                      color: AppColors.ink,
                    ),
                    title: Text(book.displayTitle(), style: AppText.label),
                    subtitle: Text(book.displayLine(), style: AppText.body),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Get.toNamed(
                      book.saved.isEmpty
                          ? AppRoutes.address
                          : AppRoutes.addresses,
                    ),
                  ),
                  const Divider(),
                  Text(
                    'flow.when'.tr,
                    style: AppText.screen.copyWith(fontSize: 20),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      IconButton(
                        onPressed: () => flow.shiftWeek(-1),
                        icon: const Icon(Icons.chevron_left),
                      ),
                      Expanded(
                        child: Text(
                          _monthLabel(week),
                          textAlign: TextAlign.center,
                          style: AppText.label.copyWith(fontSize: 16),
                        ),
                      ),
                      IconButton(
                        onPressed: () => flow.shiftWeek(1),
                        icon: const Icon(Icons.chevron_right),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      for (var i = 0; i < 7; i++)
                        Expanded(
                          child: _DayChip(
                            day: week.add(Duration(days: i)),
                            selected: _sameDay(
                              selected,
                              week.add(Duration(days: i)),
                            ),
                            onTap: () =>
                                flow.selectDay(week.add(Duration(days: i))),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'flow.when'.tr,
                          style: AppText.label.copyWith(fontSize: 16),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          'flow.dubaiTime'.tr,
                          style: AppText.body,
                          textAlign: TextAlign.end,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (flow.slotsLoading.value)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 24),
                      child: Center(
                        child: CircularProgressIndicator(color: AppColors.ink),
                      ),
                    )
                  else if (live && slots.isEmpty)
                    Text('flow.noTimes'.tr, style: AppText.body)
                  else
                    for (final period in ['flow.morning', 'flow.afternoon'])
                      if (slots.any((slot) => slot.periodKey == period)) ...[
                        Padding(
                          padding: const EdgeInsets.only(top: 8, bottom: 8),
                          child: Text(period.tr, style: AppText.body),
                        ),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final item in slots.where(
                              (slot) => slot.periodKey == period,
                            ))
                              _SlotChip(
                                slot: item,
                                selected: chosen == item.label,
                                onTap: item.unavailable
                                    ? null
                                    : () => flow.selectSlot(item),
                              ),
                          ],
                        ),
                      ],
                  const SizedBox(height: 12),
                  Text('flow.timesNote'.tr, style: AppText.body),
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppColors.canvas,
                      border: Border.all(color: AppColors.line),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('flow.policy'.tr, style: AppText.label),
                        const SizedBox(height: 6),
                        Text(
                          flow.quotedTotal.value == 0
                              ? 'receipt.freePolicy'.tr
                              : 'receipt.policySummary'.tr,
                          style: AppText.body,
                        ),
                        TextButton(
                          style: TextButton.styleFrom(
                            alignment: AlignmentDirectional.centerStart,
                            padding: EdgeInsets.zero,
                          ),
                          onPressed: openTerms,
                          child: Text('summary.readPolicy'.tr),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: AppColors.line)),
              ),
              child: SafeArea(
                top: false,
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (flow.quotedTotal.value == 0)
                            ZeroPriceLabel(
                              original: flow.quotedOriginalTotal.value,
                              style: AppText.screen.copyWith(fontSize: 20),
                            )
                          else
                            Text(
                              formatAed(flow.total),
                              style: AppText.screen.copyWith(fontSize: 20),
                            ),
                          Text('flow.inclVat'.tr, style: AppText.body),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: HourxButton(
                        label: 'flow.review'.tr,
                        busy: live && flow.quoteLoading.value,
                        onPressed: () async {
                          if (!flow.hasAvailableSlot) return;
                          if (live && !await flow.ensureQuote()) return;
                          if (!flow.hasAvailableSlot) return;
                          Get.toNamed(AppRoutes.review);
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      }),
    );
  }
}

class _Steps extends StatelessWidget {
  const _Steps({required this.active});

  final int active;

  @override
  Widget build(BuildContext context) {
    const keys = ['flow.stepService', 'flow.stepVisit', 'flow.stepReview'];
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      runSpacing: 6,
      children: [
        for (var i = 0; i < keys.length; i++) ...[
          Text(
            keys[i].tr,
            style: AppText.label.copyWith(
              color: i == active ? AppColors.ink : AppColors.mist,
            ),
          ),
          if (i != keys.length - 1)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 6),
              child: Text('·'),
            ),
        ],
      ],
    );
  }
}

class _ServiceStrip extends StatelessWidget {
  const _ServiceStrip({required this.title, this.imageUrl});

  final String title;
  final String? imageUrl;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: SizedBox(
            width: 72,
            height: 62,
            child: ColoredBox(
              color: AppColors.mintSoft,
              child: imageUrl?.isNotEmpty == true
                  ? Image.network(
                      imageUrl!,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => const Icon(
                        Icons.home_repair_service_outlined,
                        color: AppColors.ink,
                      ),
                    )
                  : const Icon(
                      Icons.home_repair_service_outlined,
                      color: AppColors.ink,
                    ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(title, style: AppText.label.copyWith(fontSize: 16)),
        ),
        TextButton(onPressed: Get.back, child: Text('flow.edit'.tr)),
      ],
    );
  }
}

class _DayChip extends StatelessWidget {
  const _DayChip({
    required this.day,
    required this.selected,
    required this.onTap,
  });

  final DateTime day;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final start = dubaiToday();
    final enabled = !DateTime(day.year, day.month, day.day).isBefore(start);
    const weeks = [
      'book.mon',
      'book.tue',
      'book.wed',
      'book.thu',
      'book.fri',
      'book.sat',
      'book.sun',
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3),
      child: Material(
        color: selected ? AppColors.mintSoft : AppColors.paper,
        borderRadius: BorderRadius.circular(9),
        child: InkWell(
          onTap: enabled ? onTap : null,
          borderRadius: BorderRadius.circular(9),
          child: Container(
            height: 64,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(9),
              border: Border.all(
                color: selected ? AppColors.mint : AppColors.line,
              ),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    weeks[day.weekday - 1].tr,
                    maxLines: 1,
                    style: AppText.body.copyWith(
                      fontSize: 11,
                      color: selected ? AppColors.ink : AppColors.mist,
                    ),
                  ),
                ),
                const SizedBox(height: 3),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '${day.month}/${day.day}',
                    maxLines: 1,
                    style: AppText.label.copyWith(
                      color: enabled ? AppColors.ink : AppColors.mist,
                    ),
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

class _SlotChip extends StatelessWidget {
  const _SlotChip({
    required this.slot,
    required this.selected,
    required this.onTap,
  });

  final VisitSlot slot;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final disabled = onTap == null;
    return Material(
      color: selected ? AppColors.mintSoft : AppColors.paper,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(9),
        side: BorderSide(color: selected ? AppColors.mint : AppColors.line),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(9),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Text(
            disabled ? '${slot.label} · ${'flow.unavailable'.tr}' : slot.label,
            textAlign: TextAlign.center,
            style: AppText.label.copyWith(
              fontSize: 12,
              color: disabled ? AppColors.mist : AppColors.ink,
            ),
          ),
        ),
      ),
    );
  }
}

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

String _monthLabel(DateTime day) {
  const months = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];
  if (Get.locale?.languageCode == 'zh') return '${day.year}年${day.month}月';
  return '${months[day.month - 1]} ${day.year}';
}
