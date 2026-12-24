import 'package:get/get.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/catalog/catalog_data.dart';

class VoucherQuote {
  const VoucherQuote({
    required this.code,
    required this.discount,
    required this.subtotal,
    required this.tax,
    required this.total,
  });

  final String code;
  final num discount;
  final num subtotal;
  final num tax;
  final num total;

  bool samePrice(VoucherQuote other) =>
      code == other.code &&
      (discount - other.discount).abs() < 0.005 &&
      (subtotal - other.subtotal).abs() < 0.005 &&
      (tax - other.tax).abs() < 0.005 &&
      (total - other.total).abs() < 0.005;
}

Future<VoucherQuote> verifyVoucher(
  ApiClient client,
  String code,
  Map<String, dynamic> body,
) async {
  code = code.trim();
  if (code.isEmpty) throw ApiException('voucher.enter'.tr);
  final auth = Get.find<AuthController>();
  final session = auth.session.value;
  if (session == null || !auth.isLoggedIn) {
    throw ApiException('voucher.signIn'.tr);
  }
  final revision = auth.revision;
  final result = await client.postForSession(
    '/client/coupon/verify',
    {...body, 'couponCode': code},
    session: session,
    revision: revision,
  );
  if (auth.revision != revision || !identical(auth.session.value, session)) {
    throw ApiException('auth.sessionChanged'.tr);
  }
  if (result is! Map || result['usable'] != true) {
    final localized = result is Map ? result['messageI18n'] : null;
    final locale = Get.locale?.languageCode ?? 'en';
    final languages = {
      locale,
      if (locale == 'zh') 'zh-CN',
      'en',
      if (locale != 'en') 'zh',
    };
    final message =
        [
              if (localized is Map)
                for (final language in languages) localized[language],
              if (result is Map) result['message'],
            ]
            .map((value) => catalogDisplayText(value, language: locale))
            .whereType<String>()
            .firstWhere(
              (value) => value.isNotEmpty,
              orElse: () => 'voucher.unavailable'.tr,
            );
    throw ApiException(message);
  }
  num? amount(String key) {
    final value = num.tryParse('${result[key]}');
    return value != null && value.isFinite && value >= 0 ? value : null;
  }

  final discount = amount('discountAmount');
  final subtotal = amount('payableWithoutTax');
  final tax = amount('payableTax');
  final total = amount('payableWithTax');
  if (discount == null ||
      discount <= 0 ||
      subtotal == null ||
      tax == null ||
      total == null ||
      (subtotal + tax - total).abs() > 0.02) {
    throw ApiException('voucher.unavailable'.tr);
  }
  final canonical = '${result['couponCode'] ?? ''}'.trim();
  return VoucherQuote(
    code: canonical.isEmpty ? code : canonical,
    discount: discount,
    subtotal: subtotal,
    tax: tax,
    total: total,
  );
}

class OrderCouponAmounts {
  const OrderCouponAmounts({
    required this.code,
    required this.discount,
    required this.subtotal,
    required this.tax,
    required this.total,
  });

  final String code;
  final num discount;
  final num subtotal;
  final num tax;
  final num total;

  VoucherQuote? get voucher {
    if (code.isEmpty || discount <= 0) return null;
    return VoucherQuote(
      code: code,
      discount: discount,
      subtotal: subtotal,
      tax: tax,
      total: total,
    );
  }
}

/// Locks or clears a coupon on an unpaid order. An empty code removes it.
Future<OrderCouponAmounts> applyOrderCoupon(
  ApiClient client,
  String orderId,
  String code,
) async {
  code = code.trim();
  final auth = Get.find<AuthController>();
  final session = auth.session.value;
  if (session == null || !auth.isLoggedIn) {
    throw ApiException('voucher.signIn'.tr);
  }
  final revision = auth.revision;
  final result = await client.postForSession(
    '/client/order/coupon',
    {'orderId': int.tryParse(orderId) ?? orderId, 'couponCode': code},
    session: session,
    revision: revision,
  );
  if (auth.revision != revision || !identical(auth.session.value, session)) {
    throw ApiException('auth.sessionChanged'.tr);
  }
  if (result is! Map) throw ApiException('voucher.unavailable'.tr);
  num? amount(String key) {
    final value = num.tryParse('${result[key]}');
    return value != null && value.isFinite && value >= 0 ? value : null;
  }

  final discount = amount('discountAmount') ?? 0;
  final subtotal = amount('amountWithoutTax');
  final tax = amount('taxAmount');
  final total = amount('amountWithTax');
  if (subtotal == null ||
      tax == null ||
      total == null ||
      (subtotal + tax - total).abs() > 0.02) {
    throw ApiException('voucher.unavailable'.tr);
  }
  final canonical = '${result['couponCode'] ?? ''}'.trim();
  if (code.isNotEmpty && (canonical.isEmpty || discount <= 0)) {
    throw ApiException('voucher.unavailable'.tr);
  }
  return OrderCouponAmounts(
    code: code.isEmpty ? '' : (canonical.isEmpty ? code : canonical),
    discount: discount,
    subtotal: subtotal,
    tax: tax,
    total: total,
  );
}
