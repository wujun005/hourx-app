import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:get/get.dart';
import 'package:hourx_app/core/config/app_config.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/core/storage/key_value_store.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:uuid/uuid.dart';

/// Persist only an opaque request ID under a digest. A lost response or process
/// restart can then recover the original checkout without storing card data,
/// secrets, addresses or the request itself.
class CheckoutRequest {
  CheckoutRequest._(this._store, this._key, this.id);
  final KeyValueStore _store;
  final String _key;
  final String id;

  static Object? _canonical(Object? value) {
    if (value is List) return value.map(_canonical).toList();
    if (value is Map) {
      final keys = value.keys.cast<String>().toList()..sort();
      return {for (final key in keys) key: _canonical(value[key])};
    }
    return value;
  }

  static Future<CheckoutRequest> begin(
    KeyValueStore store,
    String path,
    Map<String, dynamic> body,
  ) async {
    final auth = Get.find<AuthController>();
    final identity = auth.sessionIdentity;
    final revision = auth.revision;
    if (!auth.isLoggedIn || identity == null) {
      throw ApiException('auth.sessionChanged'.tr);
    }
    final payload = jsonEncode([
      AppConfig.apiBaseUrl,
      identity,
      path,
      _canonical(body),
    ]);
    final key = 'hourx.checkout.${sha256.convert(utf8.encode(payload))}';
    final previous = store.readString(key);
    final id = previous ?? const Uuid().v4();
    if (previous == null) await store.writeString(key, id);
    if (revision != auth.revision ||
        identity != auth.sessionIdentity ||
        !auth.isLoggedIn) {
      throw ApiException('auth.sessionChanged'.tr);
    }
    return CheckoutRequest._(store, key, id);
  }

  /// A stale completion must never erase the next independent request.
  Future<void> complete() async {
    if (_store.readString(_key) == id) await _store.writeString(_key, null);
  }
}
