import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' hide Response;
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/core/storage/key_value_store.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/auth/referral.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('hourx/referral');
  const click = '0123456789abcdeffedcba9876543210';
  const handoff = 'hourxhome://referral?ref=marina&clickId=$click';
  const clickHeader = 'X-Referral-Click-Id';
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late ReferralDraft draft;
  late AuthController auth;
  late MemoryStore store;
  late AuthRepository repo;
  late ApiClient client;
  late List<RequestOptions> sent;
  late bool reject;

  Future<void> open(String uri) => messenger.handlePlatformMessage(
    channel.name,
    channel.codec.encodeMethodCall(MethodCall('onLink', uri)),
    (_) {},
  );

  setUp(() {
    Get.testMode = true;
    store = MemoryStore();
    draft = Get.put(ReferralDraft(store));
    auth = Get.put(AuthController(store));
    sent = [];
    reject = false;
    final dio = Dio(BaseOptions(baseUrl: 'https://testing.invalid/client-api'));
    client = ApiClient(dio: dio);
    repo = AuthRepository(client);
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          sent.add(options);
          handler.resolve(
            Response(
              requestOptions: options,
              data: reject
                  ? {'success': false, 'message': 'Invalid verification code'}
                  : {
                      'success': true,
                      'data': {'token': 'token', 'userId': 71},
                    },
            ),
          );
        },
      ),
    );
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    channel.setMethodCallHandler(null);
    Get.reset();
  });

  test('codes and storefront links use only a single valid channel', () {
    expect(parseReferral(' dxB_٤۲-test '), 'DXB_42-TEST');
    expect(parseReferral('A' * 32), 'A' * 32);
    expect(parseReferral('https://hourxhome.com/?ref=sPa7'), 'SPA7');
    expect(parseReferral('https://www.hourxhome.com/h5/#/?ref=ad%2D1'), 'AD-1');
    expect(parseReferral('hourxhome://referral?ref=event2'), 'EVENT2');
    draft.input.text = 'https://www.hourxhome.com/services/detail/80?ref=spa&freeCode=HX-FREE-ABCD12345678';
    expect(draft.input.text, 'SPA');
    expect(draft.validate(), isTrue);
    for (final text in [
      'abc.123',
      'A' * 33,
      'HX-FREE-ABCD12345678',
      'bad\ncode',
      'https://hourxhome.com/?couponCode=SALE',
      'https://hourxhome.com/?freeCode=HX-FREE-ABCD12345678',
      'https://hourxhome.com/?ref=%FF',
      'https://hourxhome.com/?ref=a&ref=b',
      'https://www.hourxhome.com/h5/?ref=a#/?ref=b',
      'https://www.hourxhome.com.example.org/?ref=a',
      'https://user@www.hourxhome.com/?ref=a',
      'hourxhome-payment://stripe-redirect?ref=bad',
      'hourxhome://referral/pay?ref=bad',
    ]) {
      draft.input.text = text;
      expect(draft.validate(), isFalse, reason: text);
      expect(draft.errorKey.value, 'auth.invalidReferral');
      expect(draft.code, isNull);
    }
    draft.input.clear();
    expect(draft.validate(), isTrue);
    expect(draft.errorKey.value, isNull);
  });

  test('only registration and OTP sign-in send the referral header', () async {
    draft.input.text = 'new_customer1';
    await repo.sendLoginCode(account: 'test@example.com');
    await repo.sendRegisterCode(
      email: 'test@example.com',
      phone: '+971500000000',
    );
    await repo.login(account: 'test@example.com', password: 'password');
    await repo.resetPassword(
      account: 'test@example.com',
      code: '123456',
      newPassword: 'password2',
    );
    await client.get('/api/client/auth/loginByVerifyCode');
    await client.post(
      'https://other.invalid/api/client/auth/registerByEmailPhone',
      {},
    );
    for (final request in sent) {
      expect(request.headers, isNot(contains('X-Referral-Code')));
      expect(request.headers, isNot(contains(clickHeader)));
      expect(request.headers, isNot(contains('X-Device-Id')));
    }
    sent.clear();
    for (final account in ['test@example.com', '+971500000000']) {
      await repo.loginByCode(account: account, code: '123456');
    }
    await repo.register(
      const RegisterRequest(
        phone: '+971500000000',
        email: 'test@example.com',
        password: 'password',
        code: '123456',
      ),
    );
    expect(sent.map((r) => r.path), [
      '/api/client/auth/loginByVerifyCode',
      '/api/client/auth/loginByVerifyCode',
      '/api/client/auth/registerByEmailPhone',
    ]);
    for (final request in sent) {
      expect(request.headers['X-Referral-Code'], 'NEW_CUSTOMER1');
      expect(request.headers, isNot(contains(clickHeader)));
      expect(request.headers['X-Device-Id'], draft.deviceId);
      expect(request.uri.query, isEmpty);
      expect(request.data['code'], '123456');
      expect(request.data, isNot(contains('couponCode')));
      expect(request.data.toString(), isNot(contains('NEW_CUSTOMER1')));
    }
  });

  test(
    'handoff only associates the existing visit with OTP or signup',
    () async {
      messenger.setMockMethodCallHandler(channel, (_) async => handoff);
      await draft.listenForLinks(signedIn: () => auth.isLoggedIn);
      expect(draft.validate(), isTrue);
      expect(sent, isEmpty);
      await repo.sendLoginCode(account: 'test@example.com');
      expect(sent.single.headers, isNot(contains(clickHeader)));
      reject = true;
      await expectLater(
        repo.loginByCode(account: 'test@example.com', code: '123456'),
        throwsA(isA<ApiException>()),
      );
      expect(sent.last.headers[clickHeader], click);
      reject = false;
      final registration = repo.register(
        const RegisterRequest(
          phone: '+971500000000',
          email: 'test@example.com',
          password: 'password',
          code: '123456',
        ),
      );
      await open('hourxhome://referral?ref=other&clickId=${'a' * 32}');
      final session = await registration;
      expect(sent, hasLength(3));
      expect(sent.last.headers['X-Referral-Code'], 'MARINA');
      expect(sent.last.headers[clickHeader], click);
      expect(sent.last.data.toString(), isNot(contains(click)));
      expect(draft.clickId, 'a' * 32);
      await auth.adopt(session);
      expect(draft.clickId, isNull);
      await open(handoff);
      expect(draft.clickId, isNull);
      await auth.logout();
      await open(handoff);
      expect(draft.clickId, click);
      await auth.logout();
      expect(draft.clickId, isNull);
      expect(ReferralDraft(store).clickId, isNull);
    },
  );

  test(
    'invalid or legacy links, edits and pastes discard stale click IDs',
    () async {
      await draft.listenForLinks(signedIn: () => auth.isLoggedIn);
      for (final link in [
        'hourxhome://referral?ref=marina',
        'hourxhome://referral?ref=marina&clickId=${click.toUpperCase()}',
        'hourxhome://referral?ref=marina&clickId=short',
        '$handoff&clickId=$click',
        '$handoff&ref=other',
        'https://www.hourxhome.com/?ref=marina&clickId=$click',
      ]) {
        await open(handoff);
        expect(draft.clickId, click);
        await open(link);
        expect(draft.clickId, isNull, reason: link);
      }
      await open(handoff);
      draft.input.text = 'OTHER';
      draft.input.text = 'MARINA';
      await repo.loginByCode(account: 'test@example.com', code: '123456');
      expect(sent.single.headers['X-Referral-Code'], 'MARINA');
      expect(sent.single.headers, isNot(contains(clickHeader)));
      draft.input.clear();
      draft.input.text = handoff;
      expect(draft.code, 'MARINA');
      expect(draft.clickId, isNull);
    },
  );

  test(
    'snapshot per request, retain on failure, clear on sign-in and logout',
    () async {
      draft.input.text = 'first';
      reject = true;
      final attempt = repo.loginByCode(
        account: 'test@example.com',
        code: '123456',
      );
      draft.input.text = 'second';
      await expectLater(attempt, throwsA(isA<ApiException>()));
      expect(sent.single.headers['X-Referral-Code'], 'FIRST');
      expect(draft.code, 'SECOND');
      reject = false;
      final session = await repo.loginByCode(
        account: 'test@example.com',
        code: '654321',
      );
      expect(sent.last.headers['X-Referral-Code'], 'SECOND');
      await auth.adopt(session);
      expect(draft.input.text, isEmpty);
      draft.input.text = 'pending';
      await repo.loginByCode(account: 'other@example.com', code: '123456');
      expect(sent.last.headers, isNot(contains('X-Referral-Code')));
      await auth.logout();
      expect(draft.input.text, isEmpty);
      await repo.loginByCode(account: 'other@example.com', code: '123456');
      expect(sent.last.headers, isNot(contains('X-Referral-Code')));
      expect(
        sent.last.headers['X-Device-Id'],
        sent.first.headers['X-Device-Id'],
      );
    },
  );

  test('session-bound trial and payment calls keep their own coupon', () async {
    const session = Session(token: 'test', account: 'person');
    await auth.adopt(session);
    draft.input.text = 'channel';
    for (final path in [
      '/client/coupon/verify',
      '/client/order/coupon',
      '/client/order/place',
      '/client/order/placePackage',
      '/client/cart/checkout',
      '/client/payment/create',
    ]) {
      await client.postForSession(
        path,
        {'couponCode': 'SALE'},
        session: session,
        revision: auth.revision,
      );
      expect(sent.last.headers, isNot(contains('X-Referral-Code')));
      expect(sent.last.headers['X-Device-Id'], draft.deviceId);
      expect(sent.last.data, {'couponCode': 'SALE'});
    }
    expect(draft.deviceId, matches(RegExp(r'^[a-f0-9]{32}$')));
    final restarted = ReferralDraft(store);
    expect(restarted.deviceId, draft.deviceId);
    expect(restarted.code, isNull);
    expect(ReferralDraft(MemoryStore()).deviceId, isNot(draft.deviceId));
  });

  test(
    'cold and warm app links fill anonymous forms without overriding edits',
    () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'takeInitialLink');
        return 'hourxhome://referral?ref=cold';
      });
      await draft.listenForLinks(signedIn: () => auth.isLoggedIn);
      expect(draft.code, 'COLD');
      await open('hourxhome://referral?ref=warm');
      expect(draft.code, 'WARM');
      await open('hourxhome-payment://stripe-redirect?ref=NO');
      await open('hourxhome://referral?ref=aa&ref=bb');
      expect(draft.code, 'WARM');
      draft.input.text = 'manual';
      await open('hourxhome://referral?ref=other');
      expect(draft.code, 'MANUAL');
      await auth.adopt(const Session(token: 'test', account: 'person'));
      await open('hourxhome://referral?ref=ignore');
      expect(draft.code, isNull);
    },
  );

  test('a late initial link cannot replace a newer live link', () async {
    final cold = Completer<String>();
    messenger.setMockMethodCallHandler(channel, (_) => cold.future);
    final ready = draft.listenForLinks(signedIn: () => false);
    await open('hourxhome://referral?ref=latest');
    cold.complete('hourxhome://referral?ref=early');
    await ready;
    expect(draft.code, 'LATEST');
  });

  test('a pending app link cannot carry tracking across logout', () async {
    final cold = Completer<String>();
    messenger.setMockMethodCallHandler(channel, (_) => cold.future);
    final ready = draft.listenForLinks(signedIn: () => auth.isLoggedIn);
    await auth.logout();
    cold.complete(handoff);
    await ready;
    expect(draft.code, isNull);
    expect(draft.clickId, isNull);
    await open(handoff);
    expect(draft.clickId, click);
  });
}
