import 'package:hourx_app/features/commerce/checkout_request.dart';
import 'package:hourx_app/features/commerce/voucher_quote.dart';

/// Strict decimal-to-fils conversion. Do not silently round a malformed quote.
int? aedFils(Object? value) {
  final n = value is num ? value : num.tryParse('$value');
  if (n == null || n < 0 || !n.isFinite) return null;
  final minor = n * 100;
  if (!minor.isFinite || (minor - minor.round()).abs() > 0.000001) return null;
  return minor.round();
}

const minimumChargeFils = 200;

class CheckoutSelection {
  const CheckoutSelection({required this.label, required this.value});
  final String label;
  final String value;
}

class CheckoutDraft {
  const CheckoutDraft({
    required this.mode,
    required this.title,
    required this.spuId,
    required this.skuDetail,
    this.orderId,
    this.packageVisitNumber,
    this.cartItemId,
    this.imageUrl,
    this.subtotal,
    this.tax,
    this.total,
    this.originalSubtotal,
    this.originalTotal,
    this.voucher,
    this.serviceDay,
    this.timeRange,
    this.timeLabel,
    this.selections = const [],
    this.scopeHtml = '',
    this.noticeHtml = '',
    this.addressId,
    this.remark = '',
    this.onOrderCreated,
  });

  /// `cart` adds the configured service to the booking cart.
  /// `cartPackage` asks for the first visit, then adds the package.
  /// `pay` saves a visit on an existing order. `book` and `bookPackage`
  /// create the order after address, time and final quote confirmation.
  final String mode;
  final String title;
  final String spuId;
  final Map<String, dynamic> skuDetail;
  final String? orderId;
  final int? packageVisitNumber;
  final String? cartItemId;
  final String? imageUrl;
  final num? subtotal;
  final num? tax;
  final num? total;
  final num? originalSubtotal;
  final num? originalTotal;
  final VoucherQuote? voucher;
  final DateTime? serviceDay;
  final int? timeRange;
  final String? timeLabel;
  final List<CheckoutSelection> selections;
  final String scopeHtml;
  final String noticeHtml;
  final String? addressId;
  final String remark;
  final void Function(String orderId)? onOrderCreated;

  bool get schedulesCartPackage => mode == 'cartPackageSchedule';
  bool get addsPackageToCart => mode == 'cartPackage';
  bool get opensPackageCheckout => mode == 'bookPackage';
  bool get pays =>
      mode != 'cart' && !schedulesCartPackage && !addsPackageToCart;
}

class PaymentLaunch {
  const PaymentLaunch({
    required this.clientSecret,
    this.customerSession,
    this.approvalUrl,
    this.orderId,
    this.orderIds = const [],
    this.amount,
    this.addonPaymentId,
    this.request,
    this.setup = false,
    this.paid = false,
  });

  final String clientSecret;
  final String? customerSession;
  final String? approvalUrl;
  final String? orderId;
  final List<String> orderIds;
  final num? amount;
  final String? addonPaymentId;
  final CheckoutRequest? request;
  final bool setup;
  final bool paid;

  /// A zero amount alone does not mean that the backend confirmed the order.
  static bool isPaidZero(Map source) {
    final method = source['paymentMethod'];
    final amount = source['amount'];
    return source['paid'] == true &&
        (method == null || method.toString().toUpperCase() == 'ZERO_PRICE') &&
        (amount == null || num.tryParse('$amount') == 0);
  }
}

class PaymentConfirmation {
  const PaymentConfirmation({
    required this.orderIds,
    required this.accountIdentity,
    this.amountPaid,
    this.title,
    this.visitWhen,
    this.address,
  });

  final List<String> orderIds;
  final String? accountIdentity;
  final num? amountPaid;
  final String? title;
  final String? visitWhen;
  final String? address;
}
