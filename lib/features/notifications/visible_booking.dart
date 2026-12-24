import 'package:flutter/material.dart';
import 'package:hourx_app/features/notifications/customer_push.dart';
import 'package:hourx_app/features/orders/order_repository.dart';

/// Only the current route may consume a notification. A receipt can contain
/// several orders, and another detail page may be mounted underneath it.
class VisibleBooking {
  VisibleBooking._(this.route, this.order, this.refresh, this.isDetail);

  final ModalRoute<dynamic> route;
  final RemoteOrder order;
  final VoidCallback refresh;
  final bool isDetail;

  static final _views = <VisibleBooking>{};
  static final _banners = Expando<PushOrderLink>();

  bool matches(PushOrderLink link) =>
      order.id == link.orderNo && order.isPackage == link.isPackage;

  static VisibleBooking? find(PushOrderLink link) => _views
      .where((view) => view.route.isCurrent && view.matches(link))
      .firstOrNull;

  static VisibleBooking? register(
    BuildContext context,
    RemoteOrder order, {
    required VoidCallback refresh,
    required bool isDetail,
  }) {
    final route = ModalRoute.of(context);
    if (route == null) return null;
    final view = VisibleBooking._(route, order, refresh, isDetail);
    _views.add(view);
    // A banner can arrive before the receipt loads or before the detail
    // route builds. Never dismiss a newer toast, e.g. cancellation success.
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger != null && _banners[messenger] != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final banner = _banners[messenger];
        if (messenger.mounted && banner != null && find(banner) != null) {
          messenger.hideCurrentSnackBar();
        }
      });
    }
    return view;
  }

  void dispose() => _views.remove(this);

  static void bannerShown(
    ScaffoldMessengerState messenger,
    PushOrderLink link,
  ) {
    _banners[messenger] = link;
    if (find(link) != null) messenger.hideCurrentSnackBar();
  }

  static void bannerClosed(
    ScaffoldMessengerState messenger,
    PushOrderLink link,
  ) {
    if (identical(_banners[messenger], link)) _banners[messenger] = null;
  }
}
