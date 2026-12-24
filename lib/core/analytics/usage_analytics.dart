import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:hourx_app/core/config/app_config.dart';
import 'package:hourx_app/core/storage/key_value_store.dart';
import 'package:hourx_app/features/auth/auth_service.dart';

const usageAnonymousKey = 'hourx.analytics.anonymousId';

String usagePlatform() {
  if (kIsWeb) return 'web';
  return switch (defaultTargetPlatform) {
    TargetPlatform.iOS => 'ios',
    TargetPlatform.android => 'android',
    _ => 'android',
  };
}

String normalizeUsageChannel(String value) {
  final text = value.trim().toLowerCase();
  if (text.isEmpty ||
      text.startsWith('pm_') ||
      text.startsWith('pi_') ||
      text.startsWith('seti_')) {
    return '';
  }
  if (text.contains('apple')) return 'apple_pay';
  if (text.contains('google')) return 'google_pay';
  if (text.contains('paypal')) return 'paypal';
  if (text == 'link' || RegExp(r'(^|[\s_-])link($|[\s_-])').hasMatch(text)) {
    return 'link';
  }
  if (text.contains('visa') ||
      text.contains('master') ||
      text.contains('amex') ||
      text.contains('union') ||
      text.contains('card') ||
      text.contains('银行卡') ||
      text.contains('信用卡')) {
    return 'card';
  }
  if (text == 'stripe') return 'stripe';
  return 'other';
}

class UsageTracker {
  UsageTracker({
    required this.platform,
    required this.read,
    required this.write,
    required this.post,
    this.now,
    this.user,
    this.createId,
  });

  final String platform;
  final String? Function(String key) read;
  final void Function(String key, String value) write;
  final void Function(List<Map<String, dynamic>> events) post;
  final DateTime Function()? now;
  final ({String userId, String userName}) Function()? user;
  final String Function()? createId;

  final Set<String> _seen = {};
  String? _anonymousId;
  String? _sessionId;
  var _serial = 0;

  void track(
    String name, {
    String targetId = '',
    String orderNo = '',
    String paymentChannel = '',
  }) {
    final target = targetId.trim();
    final order = orderNo.trim();
    final key = '$name|$target|$order';
    if (_seen.contains(key)) return;
    _seen.add(key);
    final person = user?.call() ?? (userId: '', userName: '');
    try {
      post([
        {
          'eventId': _nextId(),
          'name': name,
          'occurredAt': (now?.call() ?? DateTime.now())
              .toUtc()
              .toIso8601String(),
          'anonymousId': _anonymous(),
          'sessionId': _session(),
          'userId': person.userId.trim(),
          'userName': person.userName.trim(),
          'platform': platform,
          'paymentChannel': normalizeUsageChannel(paymentChannel),
          'orderNo': order,
          'targetId': target,
        },
      ]);
    } catch (_) {
      _seen.remove(key);
    }
  }

  String _nextId() => createId?.call() ?? 'evt-${_serial++}';

  String _anonymous() {
    final cached = _anonymousId;
    if (cached != null && cached.isNotEmpty) return cached;
    final existing = read(usageAnonymousKey)?.trim() ?? '';
    if (existing.isNotEmpty) {
      _anonymousId = existing;
      return existing;
    }
    final created = _nextId();
    _anonymousId = created;
    write(usageAnonymousKey, created);
    return created;
  }

  String _session() {
    final cached = _sessionId;
    if (cached != null && cached.isNotEmpty) return cached;
    final created = _nextId();
    _sessionId = created;
    return created;
  }
}

abstract final class UsageAnalytics {
  static UsageTracker? _tracker;

  static Future<void> clearLocalIdentity(KeyValueStore store) async {
    _tracker = null;
    await store.writeString(usageAnonymousKey, null);
  }

  static UsageTracker get tracker {
    return _tracker ??= UsageTracker(
      platform: usagePlatform(),
      read: (key) {
        if (!Get.isRegistered<KeyValueStore>()) return null;
        return Get.find<KeyValueStore>().readString(key);
      },
      write: (key, value) {
        if (!Get.isRegistered<KeyValueStore>()) return;
        unawaited(Get.find<KeyValueStore>().writeString(key, value));
      },
      post: _post,
      user: () {
        if (!Get.isRegistered<AuthController>()) {
          return (userId: '', userName: '');
        }
        final session = Get.find<AuthController>().session.value;
        if (session == null || !session.isActive) {
          return (userId: '', userName: '');
        }
        return (userId: session.userId ?? '', userName: session.displayName);
      },
    );
  }

  static void home() => _safe(() => tracker.track('home_view'));

  static void serviceDetail(String id) {
    final target = id.trim();
    if (target.isEmpty) return;
    _safe(() => tracker.track('service_detail_view', targetId: target));
  }

  static void paymentView(String orderId) =>
      _safe(() => tracker.track('payment_view', orderNo: orderId.trim()));

  static void paymentSuccess(String orderId, {String channel = ''}) => _safe(
    () => tracker.track(
      'payment_success',
      orderNo: orderId.trim(),
      paymentChannel: channel,
    ),
  );

  static void _safe(void Function() run) {
    try {
      run();
    } catch (_) {
      // Usage stats must never interrupt booking or payment.
    }
  }

  static bool get _allowNetwork {
    try {
      return !WidgetsBinding.instance.runtimeType.toString().contains('Test');
    } catch (_) {
      return false;
    }
  }

  static void _post(List<Map<String, dynamic>> events) {
    if (!_allowNetwork) return;
    final dio = Dio(
      BaseOptions(
        baseUrl: AppConfig.apiBaseUrl,
        connectTimeout: const Duration(seconds: 4),
        receiveTimeout: const Duration(seconds: 4),
        sendTimeout: const Duration(seconds: 4),
        headers: const {
          'Accept': 'application/json',
          'Content-Type': 'application/json',
        },
      ),
    );
    unawaited(
      dio
          .post('/client/analytics/events', data: {'events': events})
          .then<void>((_) {}, onError: (_) {}),
    );
  }
}
