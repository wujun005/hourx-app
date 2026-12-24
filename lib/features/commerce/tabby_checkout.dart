import 'package:get/get.dart';
import 'package:hourx_app/core/config/app_config.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/core/storage/key_value_store.dart';
import 'package:hourx_app/features/auth/auth_service.dart';

enum TabbyStatus { pending, paid, rejected, expired, notStarted }

class TabbyAvailability {
  const TabbyAvailability({required this.available, required this.active});

  final bool available;
  final bool active;
}

class TabbyPayment {
  const TabbyPayment(this.status, {this.checkoutUrl, this.amount, this.reason});

  final TabbyStatus status;
  final Uri? checkoutUrl;
  final num? amount;
  final String? reason;

  factory TabbyPayment.fromResponse(dynamic response) {
    if (response is! Map) throw const FormatException('Tabby payment');
    final status = switch (response['status']) {
      'pending' => TabbyStatus.pending,
      'paid' => TabbyStatus.paid,
      'rejected' => TabbyStatus.rejected,
      'expired' => TabbyStatus.expired,
      'not_started' => TabbyStatus.notStarted,
      _ => throw const FormatException('Tabby status'),
    };
    final value = response['amount'];
    final amount = value is num ? value : num.tryParse(value?.toString() ?? '');
    final currency = response['currency'];
    if ((value != null &&
            (amount == null || !amount.isFinite || amount <= 0)) ||
        (currency != null && currency != 'AED')) {
      throw const FormatException('Tabby amount');
    }
    final url = response['checkoutUrl'];
    final reason = response['reason'];
    return TabbyPayment(
      status,
      checkoutUrl: status == TabbyStatus.pending && url is String
          ? tabbyHostedCheckoutUri(url)
          : null,
      amount: amount,
      reason: reason is String ? reason : null,
    );
  }
}

Uri? tabbyHostedCheckoutUri(String value) {
  final uri = Uri.tryParse(value);
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.userInfo.isNotEmpty ||
      uri.port != 443 ||
      uri.host != 'checkout.tabby.ai') {
    return null;
  }
  return uri;
}

/// All requests and recovery data belong to the order's signed-in account.
class TabbyCheckout {
  TabbyCheckout(this._api, this._auth, this._store, this.orderId)
    : _session = _auth.session.value,
      _revision = _auth.revision,
      _identity = _auth.sessionIdentity;

  static const _basePath = '/client/payment/tabby';
  final ApiClient _api;
  final AuthController _auth;
  final KeyValueStore _store;
  final String orderId;
  final Session? _session;
  final int _revision;
  final String? _identity;

  bool get current =>
      _identity != null &&
      _auth.isLoggedIn &&
      _auth.revision == _revision &&
      identical(_auth.session.value, _session);

  String? get accountIdentity => _identity;

  static String _key(String identity) =>
      'payment.tabby.pending.${Uri.encodeComponent(identity)}';

  static String? pendingOrder(KeyValueStore store, AuthController auth) {
    final identity = auth.sessionIdentity;
    if (identity == null) return null;
    final orderId = store.readString(_key(identity));
    return orderId != null && int.tryParse(orderId) != null ? orderId : null;
  }

  bool get wasPending => current && pendingOrder(_store, _auth) == orderId;

  static TabbyCheckout? forOrder(String orderId) {
    // Shared by booking, payment retries and app-start recovery. Preserve any
    // pending record for reconciliation without reopening checkout.
    if (!AppConfig.tabbyEnabled ||
        !Get.isRegistered<KeyValueStore>() ||
        !Get.isRegistered<AuthController>() ||
        !Get.isRegistered<ApiClient>()) {
      return null;
    }
    final checkout = TabbyCheckout(
      Get.find<ApiClient>(),
      Get.find<AuthController>(),
      Get.find<KeyValueStore>(),
      orderId,
    );
    return checkout.current ? checkout : null;
  }

  Future<void> remember() async {
    if (current) await _store.writeString(_key(_identity!), orderId);
  }

  Future<void> forget() async {
    if (wasPending) await _store.writeString(_key(_identity!), null);
  }

  Future<TabbyAvailability> availability() async {
    if (!AppConfig.tabbyEnabled) {
      return const TabbyAvailability(available: false, active: false);
    }
    try {
      final data = await _api.getForSession(
        '$_basePath/availability',
        query: {'orderId': orderId},
        session: _session!,
        revision: _revision,
      );
      return TabbyAvailability(
        available: data is Map && data['available'] == true,
        active: wasPending || (data is Map && data['active'] == true),
      );
    } catch (_) {
      // A backend without Tabby can keep using the existing payment route.
      return TabbyAvailability(available: false, active: wasPending);
    }
  }

  Future<TabbyPayment> start() async {
    if (!AppConfig.tabbyEnabled) {
      return const TabbyPayment(TabbyStatus.notStarted, reason: 'unavailable');
    }
    return _payment('session', const {'surface': 'app'});
  }

  Future<TabbyPayment> verify() => _payment('status', const {});

  Future<TabbyPayment> _payment(String path, Map<String, String> extra) async {
    final data = await _api.postForSession(
      '$_basePath/$path',
      {'orderId': orderId, ...extra},
      session: _session!,
      revision: _revision,
    );
    return TabbyPayment.fromResponse(data);
  }
}
