import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/routes/app_routes.dart';
import 'package:hourx_app/core/ui/app_feedback.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/notifications/customer_push.dart';
import 'package:hourx_app/features/notifications/visible_booking.dart';
import 'package:hourx_app/features/orders/booking_detail_page.dart';
import 'package:hourx_app/features/orders/order_repository.dart';
import 'package:hourx_app/features/orders/orders_page.dart'
    show showOrderReview;

VoidCallback registerBookingReceipt(
  BuildContext context,
  RemoteOrder order, {
  required VoidCallback onUpdate,
}) {
  final view = VisibleBooking.register(
    context,
    order,
    refresh: onUpdate,
    isDetail: false,
  );
  return () => view?.dispose();
}

void notifyForegroundOrder(PushOrderLink link, bool Function() isCurrent) {
  if (!isCurrent()) return;
  final view = VisibleBooking.find(link);
  if (view != null) {
    // Details already refresh via CustomerPush.foregroundOrders.
    if (!view.isDetail) view.refresh();
    if (!link.requestsReview) return;
  }
  // A review is actionable even on the matching detail. Keep all order
  // identifiers out of the banner until the tap verifies ownership.
  final context = Get.context;
  if (context == null || !context.mounted) return;
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger.hideCurrentSnackBar();
  final controller = messenger.showSnackBar(
    SnackBar(
      onVisible: link.requestsReview
          ? null
          : () => VisibleBooking.bannerShown(messenger, link),
      content: Text(
        link.requestsReview
            ? 'push.reviewRequested'.tr
            : 'push.orderUpdated'.tr,
      ),
      showCloseIcon: true,
      action: SnackBarAction(
        label: link.requestsReview ? 'orders.review'.tr : 'home.viewBooking'.tr,
        onPressed: () async {
          if (isCurrent()) await openPushOrder(link);
        },
      ),
    ),
  );
  controller.closed.then((_) => VisibleBooking.bannerClosed(messenger, link));
}

Future<void> openPushOrder(PushOrderLink link) async {
  if (!await ensureLogin()) return;
  final auth = Get.find<AuthController>();
  final session = auth.session.value;
  if (session == null) return;
  final visible = VisibleBooking.find(link);
  if (!link.requestsReview && visible != null && visible.isDetail) {
    visible.refresh();
    return;
  }
  final revision = auth.revision;
  bool current() =>
      auth.isLoggedIn &&
      auth.revision == revision &&
      identical(session, auth.session.value);
  try {
    final result = await Get.find<OrderRepository>().findOwnedOrder(
      orderNo: link.orderNo,
      session: session,
      revision: revision,
    );
    if (!current()) return;
    if (result == null || result.order.isPackage != link.isPackage) {
      showToast('push.orderUnavailable'.tr);
      return;
    }
    final order = result.order;
    final context = Get.context;
    if (link.requestsReview &&
        order.statusCode == 2 &&
        // OrderListItemVO can omit paymentStatus on the owned detail.
        (order.paymentStatus == null || order.paymentStatus == 1) &&
        order.refundStatus == null &&
        !order.isUpcoming &&
        result.details['reviewed'] == false &&
        context != null &&
        context.mounted) {
      await showOrderReview(context, order, fromPush: true);
      if (current()) VisibleBooking.find(link)?.refresh();
      return;
    }
    // A stale invitation falls back to the latest details without stacking
    // another copy if the customer opened the booking during the lookup.
    final detail = VisibleBooking.find(link);
    if (detail != null && detail.isDetail) {
      if (link.requestsReview) detail.refresh();
      return;
    }
    await Get.toNamed(
      AppRoutes.bookingDetail,
      preventDuplicates: false,
      arguments: OrderDetailTarget(
        order: result.order,
        details: result.details,
        fulfillmentId: link.fulfillmentId,
        fulfillmentNo: link.fulfillmentNo,
        focus: switch (link.event) {
          'BOOKING_CONFIRMED' || 'RESCHEDULED' => OrderDetailFocus.manage,
          'PACKAGE_PURCHASED' => OrderDetailFocus.firstVisit,
          'PAYMENT_FAILED' => OrderDetailFocus.retryPayment,
          'RESCHEDULE_PROPOSED' ||
          'DELAYED' ||
          'NO_SHOW' => OrderDetailFocus.visitChanged,
          'PROVIDER_ACCEPTED' ||
          'PROVIDER_DEPARTED' ||
          'PROVIDER_ARRIVED' => OrderDetailFocus.visit,
          'CANCELLED' ||
          'CANCELLED_REFUND_ISSUED' ||
          'REFUND_ISSUED' ||
          'REFUND_SUCCEEDED' => OrderDetailFocus.refund,
          'REFUND_FAILED' || 'REFUND_DELAYED' => OrderDetailFocus.refundHelp,
          _ => null,
        },
      ),
    );
  } catch (_) {
    if (current() && VisibleBooking.find(link)?.isDetail != true) {
      showToast('push.orderUnavailable'.tr);
    }
  }
}
