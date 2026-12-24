import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:hourx_app/core/config/push_config.dart';

enum PushPermission { allowed, requestable, blocked }

abstract interface class PushPlatform {
  String get name;
  Future<PushPermission> permission({bool request = false});
  Future<String?> token();
  Future<void> deleteToken();
  Stream<String> get tokenChanges;
  Stream<Map<String, dynamic>> get opened;
  Stream<Map<String, dynamic>> get foreground;
  Future<Map<String, dynamic>?> initialOpen();
  Future<void> openSettings();
  Future<void> clearDelivered();
}

class FirebasePushPlatform implements PushPlatform {
  FirebasePushPlatform._(this._messaging);

  final FirebaseMessaging _messaging;
  static const _native = MethodChannel('hourx/push_notifications');

  static Future<FirebasePushPlatform?> initialize() async {
    final options = customerPushOptions();
    if (options == null) return null;
    await Firebase.initializeApp(options: options);
    return FirebasePushPlatform._(FirebaseMessaging.instance);
  }

  @override
  String get name =>
      defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android';

  @override
  Future<PushPermission> permission({bool request = false}) async {
    final settings = request
        ? await _messaging.requestPermission(
            alert: true,
            badge: false,
            sound: true,
          )
        : await _messaging.getNotificationSettings();
    final permission = switch (settings.authorizationStatus) {
      AuthorizationStatus.authorized ||
      AuthorizationStatus.provisional => PushPermission.allowed,
      AuthorizationStatus.notDetermined => PushPermission.requestable,
      AuthorizationStatus.denied ||
      AuthorizationStatus.deniedPermanently => PushPermission.blocked,
    };
    if (permission == PushPermission.allowed &&
        name == 'android' &&
        await _native.invokeMethod<bool>('channelEnabled') == false) {
      return PushPermission.blocked;
    }
    return permission;
  }

  @override
  Future<String?> token() async {
    if (name == 'ios' && await _messaging.getAPNSToken() == null) {
      await _native.invokeMethod<void>('registerWithAPNs');
      return null;
    }
    // The server sends to FCM tokens with the existing v1 message.token field.
    // ignore: deprecated_member_use
    return _messaging.getToken();
  }

  @override
  // ignore: deprecated_member_use
  Future<void> deleteToken() => _messaging.deleteToken();

  @override
  // ignore: deprecated_member_use
  Stream<String> get tokenChanges => _messaging.onTokenRefresh;

  @override
  Stream<Map<String, dynamic>> get opened =>
      FirebaseMessaging.onMessageOpenedApp.map((message) => message.data);

  @override
  Stream<Map<String, dynamic>> get foreground =>
      FirebaseMessaging.onMessage.map((message) => message.data);

  @override
  Future<Map<String, dynamic>?> initialOpen() async =>
      (await _messaging.getInitialMessage())?.data;

  @override
  Future<void> openSettings() => _native.invokeMethod<void>('openSettings');

  @override
  Future<void> clearDelivered() => _native.invokeMethod<void>('clearDelivered');
}
