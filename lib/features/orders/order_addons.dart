import 'package:hourx_app/features/catalog/live_catalog.dart';
import 'package:hourx_app/features/orders/order_repository.dart';

enum OrderAddonGate { allowed, syncing, package, blocked, missing }

List<OrderAddonCharge> orderAddonCharges(
  List<AddonGroup> groups,
  Map<String, int> quantities,
) => [
  for (final group in groups)
    for (final option in group.options)
      ?OrderAddonCharge.from(option, quantities[option.id] ?? 0),
];

OrderAddonGate orderAddonGate(RemoteOrder? order) {
  if (order == null || (order.id.isEmpty && order.orderId.isEmpty)) {
    return OrderAddonGate.missing;
  }
  if (order.isPackage) return OrderAddonGate.package;
  if (order.statusCode == 0) return OrderAddonGate.syncing;
  if (order.statusCode != null && !const {1, 6}.contains(order.statusCode)) {
    return OrderAddonGate.blocked;
  }
  if (order.paymentStatus == 0) return OrderAddonGate.syncing;
  return order.canAddExtras ? OrderAddonGate.allowed : OrderAddonGate.blocked;
}

/// Compute VAT per selected line, in cents, like the consumer checkout API.
class OrderAddonCharge {
  const OrderAddonCharge({
    required this.option,
    required this.quantity,
    required this.subtotalCents,
    required this.taxCents,
  });
  final AddonOption option;
  final int quantity;
  final int subtotalCents;
  final int taxCents;
  int get totalCents => subtotalCents + taxCents;

  static OrderAddonCharge? from(AddonOption option, int quantity) {
    if (quantity < 1 ||
        quantity > 99 ||
        !option.hasPrice ||
        !option.price.isFinite ||
        option.price < 0) {
      return null;
    }
    final subtotal = ((option.price * 100 + 1e-8).round()) * quantity;
    return OrderAddonCharge(
      option: option,
      quantity: quantity,
      subtotalCents: subtotal,
      taxCents: (subtotal * 0.05 + 1e-8).round(),
    );
  }
}
