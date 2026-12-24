import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' hide Response;
import 'package:hourx_app/app/routes/app_routes.dart';
import 'package:hourx_app/app/translations/app_translations.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/core/storage/key_value_store.dart';
import 'package:hourx_app/features/address/address_book.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/auth/login_page.dart';
import 'package:hourx_app/features/auth/register_page.dart';
import 'package:hourx_app/features/locale/locale_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => Get.testMode = true);
  tearDown(Get.reset);

  test('login expiry follows the documented millisecond duration', () {
    final before = DateTime.now().millisecondsSinceEpoch;
    final session = Session.fromLogin({
      'token': 'one',
      'expiresIn': 3600000,
    }, account: 'a');
    expect(
      session!.expiresAtMs!,
      inInclusiveRange(before + 3600000, before + 3601000),
    );
    expect(
      Session.fromLogin({
        'token': 'zero',
        'expiresIn': 0,
      }, account: 'a')!.isActive,
      isFalse,
    );
    expect(normalizeDialedPhone('050 123 4567', '+971'), '+971501234567');
    expect(normalizeDialedPhone('+971 50 123 4567', '+971'), '+971501234567');
  });

  test(
    'logout during a pending session write wins in memory and on disk',
    () async {
      final store = _SlowStore();
      final auth = Get.put(AuthController(store));
      final adoption = auth.adopt(const Session(token: 'late', account: 'a'));
      final failedAdoption = expectLater(
        adoption,
        throwsA(isA<ApiException>()),
      );
      await store.started.future;
      final logout = auth.logout();
      store.release.complete();
      await failedAdoption;
      await logout;
      expect(auth.session.value, isNull);
      expect(store.value, isNull);
    },
  );

  test('malformed and expired saved sessions are cleared', () async {
    for (final raw in [
      '[]',
      '{',
      jsonEncode({'token': 'old', 'expiresAtMs': 1}),
    ]) {
      final store = MemoryStore({AuthController.storageKey: raw});
      final auth = Get.put(AuthController(store));
      await Future<void>.delayed(Duration.zero);
      expect(auth.isLoggedIn, isFalse);
      expect(store.readString(AuthController.storageKey), isNull);
      Get.delete<AuthController>(force: true);
    }
  });

  testWidgets('session expiry clears reactive login state without a request', (
    tester,
  ) async {
    final auth = Get.put(AuthController(MemoryStore()));
    await auth.adopt(
      Session(
        token: 'soon',
        account: 'a',
        expiresAtMs: DateTime.now().millisecondsSinceEpoch + 100,
      ),
    );
    await tester.pump(const Duration(milliseconds: 150));
    expect(auth.session.value, isNull);
    await tester.pump();
  });

  test('late unauthorized response cannot clear a new session', () async {
    final auth = Get.put(AuthController(MemoryStore()));
    final adapter = _QueueAdapter();
    final api = _client(adapter);
    await auth.adopt(const Session(token: 'old', account: 'a'));
    final old = api.get('/private');
    await adapter.waitFor(1);
    await auth.adopt(const Session(token: 'new', account: 'b'));
    adapter.reply(0, 401, {'message': 'expired'});
    await expectLater(
      old,
      throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 401)),
    );
    expect(auth.session.value!.token, 'new');

    final current = api.get('/private');
    await adapter.waitFor(2);
    adapter.reply(1, 200, {'code': '401', 'message': 'expired'});
    await expectLater(current, throwsA(isA<ApiException>()));
    expect(auth.session.value, isNull);
  });

  test(
    'address load coalesces, replaces empty lists, and isolates accounts',
    () async {
      final store = MemoryStore({
        AddressBook.storageKey: jsonEncode({
          'items': [_address.toJson()],
        }),
      });
      final auth = Get.put(AuthController(store));
      await auth.adopt(const Session(token: 'one', account: 'a'));
      final adapter = _QueueAdapter();
      Get.put<ApiClient>(_client(adapter));
      final book = Get.put(AddressBook(store));
      final first = book.syncRemote();
      final second = book.syncRemote();
      expect(identical(first, second), isTrue);
      await adapter.waitFor(1);
      expect(book.saved, isEmpty);
      adapter.reply(0, 200, _envelope([_remote('1', 'A home')]));
      await first;
      expect(book.saved.single.title, 'A home');

      final empty = book.syncRemote();
      await adapter.waitFor(2);
      adapter.reply(1, 200, _envelope([]));
      await empty;
      expect(book.saved, isEmpty);
      expect(book.selected, isNull);

      await book.add(_address);
      await auth.logout();
      expect(book.saved, isEmpty);
      await auth.adopt(const Session(token: 'two', account: 'b'));
      expect(book.saved, isEmpty);
      await adapter.waitFor(3);
      adapter.reply(2, 200, _envelope([]));
      await book.syncRemote();
      expect(book.saved, isEmpty);
    },
  );

  test(
    'an old address response cannot replace a new account address list',
    () async {
      final auth = Get.put(AuthController(MemoryStore()));
      await auth.adopt(const Session(token: 'one', account: 'a'));
      final adapter = _QueueAdapter();
      Get.put<ApiClient>(_client(adapter));
      final book = Get.put(AddressBook(MemoryStore()));
      final oldLoad = book.syncRemote();
      await adapter.waitFor(1);
      await auth.adopt(const Session(token: 'two', account: 'b'));
      final nextLoad = book.syncRemote();
      await adapter.waitFor(2);
      adapter.reply(1, 200, _envelope([_remote('2', 'B home')]));
      await nextLoad;
      adapter.reply(0, 200, _envelope([_remote('1', 'A home')]));
      await oldLoad;
      expect(book.saved.map((a) => a.title), ['B home']);
    },
  );

  test(
    'a pending list cannot resurrect an address deleted in the meantime',
    () async {
      final auth = Get.put(AuthController(MemoryStore()));
      await auth.adopt(const Session(token: 'one', account: 'a'));
      final adapter = _QueueAdapter();
      Get.put<ApiClient>(_client(adapter));
      final book = Get.put(AddressBook(MemoryStore()));
      final initial = book.syncRemote();
      await adapter.waitFor(1);
      adapter.reply(0, 200, _envelope([_remote('1', 'A home')]));
      await initial;
      final list = book.syncRemote();
      await adapter.waitFor(2);
      final removal = book.remove('1');
      final duplicate = book.remove('1');
      await adapter.waitFor(3);
      adapter.reply(2, 200, _envelope(null));
      await Future.wait([removal, duplicate]);
      adapter.reply(1, 200, _envelope([_remote('1', 'A home')]));
      await list;
      expect(book.saved, isEmpty);
      expect(
        adapter.requests.where((r) => r.path.endsWith('/delete')),
        hasLength(1),
      );
    },
  );

  test(
    'login and registration guard duplicate submits and recover after failure',
    () async {
      final adapter = _QueueAdapter();
      Get.put(AuthController(MemoryStore()));
      Get.put(AuthRepository(_client(adapter)));
      final login = Get.put(LoginController());
      login.accountController.text = 'test@example.com';
      login.passwordController.text = 'test-password';
      final first = login.submit();
      final duplicate = login.submit();
      await adapter.waitFor(1);
      adapter.reply(0, 400, {'message': 'Invalid credentials'});
      await Future.wait([first, duplicate]);
      expect(adapter.requests, hasLength(1));
      expect(login.submitting.value, isFalse);
      expect(login.error.value, 'Invalid credentials');

      final register = Get.put(RegisterController());
      register.phoneController.text = '0501234567';
      register.emailController.text = 'test@example.com';
      register.passwordController.text = 'test-password';
      register.codeController.text = '123456';
      final registration = register.submit();
      final repeatedRegistration = register.submit();
      await adapter.waitFor(2);
      expect((adapter.requests[1].data as Map)['phone'], '+971501234567');
      adapter.reply(1, 400, {'message': 'Code expired'});
      await Future.wait([registration, repeatedRegistration]);
      expect(adapter.requests, hasLength(2));
      expect(register.submitting.value, isFalse);
      expect(register.error.value, 'Code expired');
    },
  );

  testWidgets('registration returns to the original protected flow', (
    tester,
  ) async {
    final auth = Get.put(AuthController(MemoryStore()));
    final store = MemoryStore({LocaleController.storageKey: 'en'});
    Get.put(LocaleController(store));
    Get.put(AuthRepository(_SuccessClient()));
    var resumed = false;
    await tester.pumpWidget(
      GetMaterialApp(
        translations: AppTranslations(),
        locale: const Locale('en'),
        getPages: [
          GetPage(
            name: AppRoutes.login,
            page: () => const LoginPage(),
            binding: LoginBinding(),
          ),
          GetPage(
            name: AppRoutes.register,
            page: () => const RegisterPage(),
            binding: RegisterBinding(),
          ),
        ],
        home: Scaffold(
          body: TextButton(
            onPressed: () async {
              resumed = await ensureLogin();
            },
            child: const Text('Protected booking'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Protected booking'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'auth.create'.tr));
    await tester.pumpAndSettle();
    final reg = Get.find<RegisterController>();
    reg.phoneController.text = '0501234567';
    reg.emailController.text = 'test@example.com';
    reg.passwordController.text = 'test-password';
    reg.codeController.text = '123456';
    unawaited(reg.submit());
    await tester.pumpAndSettle();
    expect(auth.isLoggedIn, isTrue);
    expect(resumed, isTrue);
    expect(find.text('Protected booking'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

ApiClient _client(_QueueAdapter adapter) {
  final dio = Dio(BaseOptions(baseUrl: 'https://unit-test.invalid'));
  dio.httpClientAdapter = adapter;
  return ApiClient(dio: dio);
}

class _QueueAdapter implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  final replies = <Completer<ResponseBody>>[];
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    requests.add(options);
    final reply = Completer<ResponseBody>();
    replies.add(reply);
    return reply.future;
  }

  Future<void> waitFor(int count) async {
    for (var i = 0; i < 100 && requests.length < count; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(requests.length, greaterThanOrEqualTo(count));
  }

  void reply(int index, int status, Object? payload) => replies[index].complete(
    ResponseBody.fromString(
      jsonEncode(payload),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    ),
  );
  @override
  void close({bool force = false}) {}
}

class _SuccessClient extends ApiClient {
  @override
  Future<dynamic> post(String path, Map<String, dynamic> body) async => {
    'token': 'test-session',
  };
}

Map<String, dynamic> _envelope(Object? data) => {'success': true, 'data': data};
Map<String, dynamic> _remote(String id, String title) => {
  'id': id,
  'building': title,
  'address': 'Street',
  'fullName': 'Test User',
  'phone': '501234567',
};
const _address = SavedAddress(
  id: '1',
  label: 'home',
  title: 'Private home',
  line: 'Street',
  building: 'Private home',
  unit: '1',
  firstName: 'Test',
  lastName: 'User',
  phone: '501234567',
  access: '',
  placeId: 'marina',
);

class _SlowStore implements KeyValueStore {
  final started = Completer<void>();
  final release = Completer<void>();
  String? value;
  @override
  String? readString(String key) => value;
  @override
  Future<void> writeString(String key, String? next) async {
    if (!started.isCompleted) {
      started.complete();
      await release.future;
    }
    value = next;
  }
}
