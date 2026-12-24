import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/core/storage/key_value_store.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/locale/locale_controller.dart';
import 'package:hourx_app/features/notifications/customer_push.dart';
import 'package:hourx_app/features/notifications/push_platform.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late MemoryStore storage;
  late AuthController auth;
  late LocaleController locales;
  late _Platform platform;
  late _DeviceApi api;
  late List<PushOrderLink> opened;
  late List<PushOrderLink> alerted;
  const alice = Session(token: 'alice-session', account: 'alice', userId: '1');
  const bob = Session(token: 'bob-session', account: 'bob', userId: '2');

  setUp(() async {
    storage = MemoryStore();
    auth = Get.put(AuthController(storage));
    locales = Get.put(LocaleController(storage));
    await auth.adopt(alice);
    platform = _Platform();
    api = _DeviceApi();
    opened = [];
    alerted = [];
  });

  tearDown(() async {
    Get.reset();
    await platform.changes.close();
    await platform.taps.close();
    await platform.incoming.close();
  });

  CustomerPush start() => Get.put(
    CustomerPush(
      platform: platform,
      api: api,
      auth: auth,
      locales: locales,
      store: storage,
      openOrder: (link) async => opened.add(link),
      notifyForeground: (link, isCurrent) {
        if (isCurrent()) alerted.add(link);
      },
    ),
  );

  test('first sign-in requests permission and registers language and rotating token', () async {
    await auth.logout();
    platform.currentPermission = PushPermission.requestable;
    platform.permissionAfterRequest = PushPermission.allowed;
    final push = start();
    await push.syncDevice();
    expect(push.enabled.value, false);
    expect(platform.permissionRequests, 0);
    expect(api.operations, isEmpty);

    await auth.adopt(alice);
    await push.syncDevice();
    expect(push.enabled.value, true);
    expect(push.status.value, PushStatus.active);
    expect(platform.permissionRequests, 1);
    expect(api.operations, ['PUT alice-session android push-1 en']);

    await locales.setLocale(const Locale('ar'));
    await push.syncDevice();
    expect(api.operations.last, 'PUT alice-session android push-1 ar');

    platform.rotate();
    await Future<void>.delayed(Duration.zero);
    await push.syncDevice();
    expect(api.operations.sublist(2), [
      'DELETE alice-session push-1',
      'PUT alice-session android push-2 ar',
    ]);
  });

  test(
    'a stored opt-out suppresses registration and the default prompt',
    () async {
      await storage.writeString('push.enabled.id:1', 'false');
      platform.currentPermission = PushPermission.requestable;
      platform.permissionAfterRequest = PushPermission.allowed;
      final push = start();
      await push.syncDevice();
      expect(push.enabled.value, false);
      expect(push.status.value, PushStatus.off);
      expect(platform.permissionRequests, 0);
      expect(api.operations, isEmpty);

      await push.setEnabled(true);
      expect(platform.permissionRequests, 1);
      expect(push.status.value, PushStatus.active);
    },
  );

  test(
    'a restored session prompts once and respects a system refusal',
    () async {
      platform.currentPermission = PushPermission.requestable;
      platform.permissionAfterRequest = PushPermission.blocked;
      final push = start();
      await push.syncDevice();
      expect(push.enabled.value, true);
      expect(push.status.value, PushStatus.blocked);
      expect(platform.permissionRequests, 1);
      expect(api.operations, isEmpty);

      push.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await push.syncDevice();
      expect(platform.permissionRequests, 1);
      expect(api.operations, isEmpty);
    },
  );

  test('a stale backend registration is retried with a new token', () async {
    api.staleOnce = true;
    final push = start();
    await push.setEnabled(true);
    await push.syncDevice();
    expect(push.status.value, PushStatus.active);
    expect(api.operations, [
      'PUT alice-session android push-1 en',
      'DELETE alice-session push-1',
      'PUT alice-session android push-2 en',
    ]);
  });

  test(
    'denied permission has no registration and disabling clears delivery',
    () async {
      platform.currentPermission = PushPermission.blocked;
      final push = start();
      await push.syncDevice();
      await push.setEnabled(true);
      expect(push.status.value, PushStatus.blocked);
      expect(api.operations, isEmpty);
      expect(platform.permissionRequests, 0);

      await push.openSettings();
      expect(platform.settingsOpens, 1);
      platform.currentPermission = PushPermission.allowed;
      await push.syncDevice();
      expect(push.status.value, PushStatus.active);

      await push.setEnabled(false);
      expect(push.status.value, PushStatus.off);
      expect(api.operations.last, 'DELETE alice-session push-1');
      expect(platform.deleted, 1);
      expect(platform.cleared, 1);
      expect(storage.readString('push.binding'), isNull);
    },
  );

  test(
    'logout retires an in-flight token before a different account registers',
    () async {
      await storage.writeString('push.enabled.id:2', 'false');
      final registerGate = Completer<void>();
      api.blockingRegistration = registerGate;
      final push = start();
      final enabling = push.syncDevice();
      await api.registrationStarted.future;
      await auth.logout();
      await auth.adopt(bob);
      registerGate.complete();
      await enabling;
      await push.syncDevice();
      expect(push.enabled.value, false);
      expect(api.operations, [
        'PUT alice-session android push-1 en',
        'DELETE alice-session push-1',
      ]);

      await push.setEnabled(true);
      expect(api.operations.last, 'PUT bob-session android push-2 en');
    },
  );

  test(
    'cold and background taps open once and reject malformed data',
    () async {
      const data = <String, dynamic>{
        'orderNo': 'HXP123',
        'kind': 'package',
        'event': 'PROVIDER_ARRIVED',
        'notificationId': '9',
        'fulfillmentId': '78',
        'fulfillmentNo': 'HXP123-SKU1-N1',
      };
      platform.coldTap = data;
      start();
      platform.taps.add(data);
      platform.taps.add({
        ...data,
        'orderNo': 'https://outside.invalid',
        'notificationId': '10',
      });
      platform.taps.add({...data, 'kind': 'catalog', 'notificationId': '11'});
      await Future<void>.delayed(Duration.zero);
      expect(opened, hasLength(1));
      expect(opened.single.isPackage, true);
      expect(opened.single.fulfillmentId, '78');
      expect(opened.single.fulfillmentNo, 'HXP123-SKU1-N1');
    },
  );

  test(
    'review invites keep the order target and deduplicate delivery and taps',
    () async {
      const data = <String, dynamic>{
        'orderNo': 'HX42',
        'kind': 'booking',
        'event': 'REVIEW_REQUESTED',
        'notificationId': '42',
      };
      platform.coldTap = data;
      final push = start();
      await push.syncDevice();
      platform.taps.add(data);
      final other = {...data, 'notificationId': '43', 'orderNo': 'HX43'};
      platform.incoming.add(other);
      platform.incoming.add(other);
      await Future<void>.delayed(Duration.zero);
      expect(opened.single.requestsReview, isTrue);
      expect(opened.single.orderNo, 'HX42');
      expect(alerted.single.requestsReview, isTrue);
      expect(alerted.single.orderNo, 'HX43');
    },
  );

  test(
    'foreground notifications refresh once without opening the app route',
    () async {
      final push = start();
      await push.syncDevice();
      final updates = <PushOrderLink>[];
      final subscription = push.foregroundOrders.listen(updates.add);
      addTearDown(subscription.cancel);

      const data = <String, dynamic>{
        'orderNo': 'HXP123',
        'kind': 'package',
        'event': 'PROVIDER_ACCEPTED',
        'notificationId': '12',
      };
      platform.incoming.add(data);
      platform.incoming.add(data);
      platform.incoming.add({...data, 'orderNo': 'https://outside.invalid'});
      await Future<void>.delayed(Duration.zero);
      expect(updates.map((link) => link.event), ['PROVIDER_ACCEPTED']);
      expect(alerted.map((link) => link.orderNo), ['HXP123']);
      expect(opened, isEmpty);

      await push.setEnabled(false);
      platform.incoming.add({...data, 'notificationId': '13'});
      await Future<void>.delayed(Duration.zero);
      expect(updates, hasLength(1));
      expect(alerted, hasLength(1));
    },
  );
}

class _DeviceApi extends ApiClient {
  final operations = <String>[];
  final registrationStarted = Completer<void>();
  Completer<void>? blockingRegistration;
  var staleOnce = false;

  @override
  Future<dynamic> putForSession(
    String path,
    Map<String, dynamic> body, {
    required Session session,
    required int revision,
  }) async {
    expect(path, '/api/client/notifications/devices');
    operations.add(
      'PUT ${session.token} ${body['platform']} ${body['token']} ${body['locale']}',
    );
    if (!registrationStarted.isCompleted) registrationStarted.complete();
    await blockingRegistration?.future;
    if (staleOnce) {
      staleOnce = false;
      throw ApiException('Stale', code: 'PUSH_REGISTRATION_STALE');
    }
  }

  @override
  Future<void> revokePushDevice(String token, Session session) async {
    operations.add('DELETE ${session.token} $token');
  }
}

class _Platform implements PushPlatform {
  final changes = StreamController<String>.broadcast();
  final taps = StreamController<Map<String, dynamic>>.broadcast();
  final incoming = StreamController<Map<String, dynamic>>.broadcast();
  var currentPermission = PushPermission.allowed;
  PushPermission? permissionAfterRequest;
  var permissionRequests = 0;
  var settingsOpens = 0;
  var generation = 1;
  var deleted = 0;
  var cleared = 0;
  Map<String, dynamic>? coldTap;

  @override
  String get name => 'android';

  @override
  Future<PushPermission> permission({bool request = false}) async {
    if (request) {
      permissionRequests++;
      currentPermission = permissionAfterRequest ?? currentPermission;
    }
    return currentPermission;
  }

  @override
  Future<String?> token() async => 'push-$generation';

  void rotate() => changes.add('push-${++generation}');

  @override
  Future<void> deleteToken() async {
    deleted++;
    generation++;
  }

  @override
  Stream<String> get tokenChanges => changes.stream;

  @override
  Stream<Map<String, dynamic>> get opened => taps.stream;

  @override
  Stream<Map<String, dynamic>> get foreground => incoming.stream;

  @override
  Future<Map<String, dynamic>?> initialOpen() async => coldTap;

  @override
  Future<void> openSettings() async => settingsOpens++;

  @override
  Future<void> clearDelivered() async => cleared++;
}
