import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/routes/app_routes.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/features/address/address_book.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/orders/order_repository.dart';
import 'package:hourx_app/features/orders/orders_page.dart';
import 'package:hourx_app/features/locale/locale_controller.dart';
import 'package:hourx_app/features/shell/shell_controller.dart';

class HomeAddressCard extends StatelessWidget {
  const HomeAddressCard({super.key});

  Future<void> _openAddress(
    BuildContext context,
    AuthController auth,
    AddressBook book,
  ) async {
    if (!await ensureLogin() || !context.mounted) return;
    final revision = auth.revision;
    if (book.saved.isEmpty) await book.ensureFresh();
    if (!context.mounted ||
        ModalRoute.of(context)?.isCurrent == false ||
        (Get.isRegistered<ShellController>() &&
            Get.find<ShellController>().index.value != 0) ||
        auth.revision != revision ||
        !auth.isLoggedIn) {
      return;
    }
    await Get.toNamed(
      book.saved.isEmpty && book.error.value == null
          ? AppRoutes.address
          : AppRoutes.addresses,
    );
  }

  @override
  Widget build(BuildContext context) {
    final book = Get.find<AddressBook>();
    final auth = Get.find<AuthController>();
    return Obx(() {
      Get.find<LocaleController>().locale.value;
      final signedIn = auth.isLoggedIn;
      final address = signedIn ? book.selected : null;
      final loading = signedIn && book.loading.value;
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
        child: Semantics(
          label: 'home.location'.tr,
          button: true,
          child: Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              key: const ValueKey('home-address'),
              onTap: loading ? null : () => _openAddress(context, auth, book),
              borderRadius: BorderRadius.circular(12),
              child: Container(
                constraints: const BoxConstraints(minHeight: 44),
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Row(
                  children: [
                    const Icon(
                      Icons.location_on_outlined,
                      color: AppColors.sandInk,
                      size: 20,
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            address?.title ?? 'home.chooseAddress'.tr,
                            style: AppText.label.copyWith(fontSize: 12),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (address != null &&
                              address.formattedLine.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              address.formattedLine,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppText.body.copyWith(fontSize: 10),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (loading)
                      const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    else
                      const Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 18,
                        color: AppColors.mist,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    });
  }
}

/// Only paid active orders with a genuine future service date qualify.
/// Creation timestamps and locally saved demo drafts never become a next visit.
RemoteOrder? upcomingHomeOrder(Iterable<RemoteOrder> orders, {DateTime? now}) {
  final instant = now ?? DateTime.now();
  final future = orders
      .where(
        (order) =>
            order.progressStatusCode == 1 &&
            order.scheduledAt != null &&
            order.scheduledAt!.isAfter(instant),
      )
      .toList();
  future.sort((a, b) => a.scheduledAt!.compareTo(b.scheduledAt!));
  return future.firstOrNull;
}

class HomeOrderHighlights extends StatelessWidget {
  const HomeOrderHighlights({super.key});

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      Get.find<LocaleController>().locale.value;
      // Follow tab activation without creating the lazy order controller on
      // the first home frame. Returning from Orders then binds to its data.
      if (Get.isRegistered<ShellController>()) {
        Get.find<ShellController>().index.value;
      }
      if (!Get.isRegistered<OrdersController>() ||
          Get.isPrepared<OrdersController>()) {
        return const SizedBox.shrink();
      }
      final orders = Get.find<OrdersController>();
      final auth = Get.find<AuthController>();
      auth.session.value;
      if (!auth.isLoggedIn) return const SizedBox.shrink();
      final upcoming = upcomingHomeOrder(orders.remote);
      if (upcoming == null) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _SectionHeading('home.upcoming'.tr),
            const SizedBox(height: 10),
            _UpcomingCard(order: upcoming),
          ],
        ),
      );
    });
  }
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading(this.title);
  final String title;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(child: Text(title, style: AppText.title.copyWith(fontSize: 18))),
      TextButton(
        onPressed: () => Get.find<ShellController>().openOrders(1),
        style: TextButton.styleFrom(
          textStyle: AppText.label.copyWith(fontSize: 11),
          padding: const EdgeInsetsDirectional.only(start: 6),
          minimumSize: const Size(0, 36),
        ),
        child: Text('home.viewAllOrders'.tr, textAlign: TextAlign.end),
      ),
    ],
  );
}

class _UpcomingCard extends StatelessWidget {
  const _UpcomingCard({required this.order});
  final RemoteOrder order;

  @override
  Widget build(BuildContext context) {
    final time = order.scheduledAt!.toUtc().add(const Duration(hours: 4));
    final localizations = MaterialLocalizations.of(context);
    final date = localizations.formatMediumDate(time);
    final clock = localizations.formatTimeOfDay(
      TimeOfDay(hour: time.hour, minute: time.minute),
      alwaysUse24HourFormat: true,
    );
    return Material(
      color: AppColors.paper,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: const BorderSide(color: AppColors.line),
      ),
      child: InkWell(
        key: ValueKey('home-upcoming-${order.id}'),
        onTap: () => Get.toNamed(AppRoutes.bookingDetail, arguments: order),
        borderRadius: BorderRadius.circular(22),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.calendar_month_outlined,
                    color: AppColors.mint,
                    size: 24,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      order.title,
                      style: AppText.label.copyWith(fontSize: 15),
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Icon(Icons.chevron_right, size: 20),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                '$date · $clock',
                style: AppText.label.copyWith(fontSize: 13),
              ),
              const SizedBox(height: 3),
              Text(
                'flow.dubaiTime'.tr,
                style: AppText.body.copyWith(fontSize: 11),
              ),
              if (order.address.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  order.address,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.body.copyWith(fontSize: 12),
                ),
              ],
              if (order.displayStatus.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  order.displayStatus,
                  style: AppText.label.copyWith(
                    fontSize: 11,
                    color: AppColors.mint,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
