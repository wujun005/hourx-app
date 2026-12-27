import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' hide Response, FormData;
import 'package:hourx_app/app/translations/app_translations.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/core/storage/key_value_store.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/auth/login_page.dart';
import 'package:hourx_app/features/auth/register_page.dart';
import 'package:hourx_app/features/auth/reset_password_page.dart';
import 'package:hourx_app/features/auth/verification_channel.dart';
import 'package:hourx_app/features/locale/locale_controller.dart';

const _preferEmail = 'WHATSAPP_UNREACHABLE_PREFER_EMAIL';

void _expectKeyboard(WidgetTester tester, TextInputType type) {
  // iOS reads the keyboard type when attaching a client. An updateConfig
  // alone can leave the previous keyboard on screen.
  final clients = tester.testTextInput.log.where(
    (call) => call.method == 'TextInput.setClient',
  );
  expect(clients, isNotEmpty);
  final config = clients.last.arguments[1] as Map<String, dynamic>;
  expect(config['inputType'], type.toJson());
  expect(tester.testTextInput.isVisible, isTrue);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    Get.testMode = true;
    Get.addTranslations(AppTranslations().keys);
    Get.locale = const Locale('en');
  });
  tearDown(Get.reset);

  test(
    'transport preserves email fallback from business and HTTP errors',
    () async {
      for (final status in [200, 400]) {
        final dio = Dio(BaseOptions(baseUrl: 'https://unit-test.invalid'));
        dio.httpClientAdapter = _Adapter(status, {
          'success': false,
          'code': 400,
          'message': 'Use your email to receive the code.',
          'errorCode': _preferEmail,
          'data': {
            'preferEmail': true,
            'whatsappReachable': false,
            'whatsappSent': false,
            'hintEn': 'English hint',
            'hintZh': '中文提示',
          },
        });
        final api = ApiClient(dio: dio);
        await expectLater(
          api.post('/api/client/auth/sendCode', {'account': '+971501234567'}),
          throwsA(
            isA<ApiException>()
                .having((error) => error.code, 'business code', _preferEmail)
                .having(
                  isEmailVerificationRecommended,
                  'email recommended',
                  isTrue,
                )
                .having(
                  verificationErrorMessage,
                  'server message takes precedence',
                  'Use your email to receive the code.',
                ),
          ),
        );
      }
    },
  );

  test('only the structured exception triggers email guidance', () {
    for (final payload in [
      {'code': _preferEmail},
      {'message': _preferEmail},
      {'preferEmail': true},
      {
        'data': {'preferEmail': true},
      },
    ]) {
      final exception = ApiException(
        'Delivery failed',
        code: _preferEmail,
        data: payload,
      );
      expect(isEmailVerificationRecommended(exception), isFalse);
    }
    Get.locale = const Locale('zh');
    expect(
      verificationErrorMessage(
        ApiException(
          'Transport exception',
          data: {
            'errorCode': _preferEmail,
            'data': {'preferEmail': true, 'hintZh': '请改用邮箱收验证码'},
          },
        ),
      ),
      '请改用邮箱收验证码',
    );
  });

  test(
    'transport keeps English error alternatives and guards legacy Chinese',
    () async {
      for (final status in [200, 422]) {
        for (final row in [
          (
            language: 'en',
            extra: <String, String>{'msg': 'Delivery failed'},
            expected: 'Delivery failed',
          ),
          (
            language: 'en',
            extra: <String, String>{},
            expected: 'Request failed',
          ),
          (
            language: 'zh',
            extra: <String, String>{'msg': 'Delivery failed'},
            expected: '验证码发送失败',
          ),
        ]) {
          Get.locale = Locale(row.language);
          final dio = Dio(BaseOptions(baseUrl: 'https://unit-test.invalid'));
          final adapter = _Adapter(status, {
            'success': false,
            'code': 422,
            'message': '验证码发送失败',
            'errorCode': _preferEmail,
            ...row.extra,
          });
          dio.httpClientAdapter = adapter;
          await expectLater(
            ApiClient(dio: dio).get('/example'),
            throwsA(
              isA<ApiException>()
                  .having(
                    (error) => error.message,
                    'localized message',
                    row.expected,
                  )
                  .having((error) => error.code, 'business code', _preferEmail),
            ),
          );
          expect(adapter.language, row.language);
        }
      }
    },
  );

  test(
    'verification guidance respects locale, envelope and strict boolean',
    () {
      final result = VerificationCodeResult.fromPayload({
        'success': true,
        'data': {
          'preferEmail': true,
          'hintEn': '  Use the email you registered with.  ',
          'hintZh': '请查收注册邮箱。',
        },
      });
      expect(result.guidance, 'Use the email you registered with.');
      Get.locale = const Locale('zh');
      expect(result.guidance, '请查收注册邮箱。');
      Get.locale = const Locale('ar');
      expect(result.guidance, 'Use the email you registered with.');
      expect(
        VerificationCodeResult.fromPayload({
          'success': true,
          'data': {'preferEmail': 'true'},
        }).preferEmail,
        isFalse,
      );
      expect(
        VerificationCodeResult.fromPayload({
          'success': true,
          'data': {'preferEmail': true, 'hintEn': 123},
        }).guidance,
        'auth.preferEmail'.tr,
      );
      expect(
        VerificationCodeResult.fromPayload({
          'success': true,
          'preferEmail': true,
        }).preferEmail,
        isFalse,
      );
      expect(
        VerificationCodeResult.fromPayload(null).message(email: true),
        'auth.emailCodeSent'.tr,
      );
    },
  );

  for (final reset in [false, true]) {
    testWidgets(
      '${reset ? 'reset' : 'login'} switches the native keyboard with the channel',
      (tester) async {
        Get.put(
          LocaleController(MemoryStore({LocaleController.storageKey: 'en'})),
        );
        if (!reset) Get.put(LoginController());
        await tester.pumpWidget(
          GetMaterialApp(
            translations: AppTranslations(),
            locale: const Locale('en'),
            home: reset
                ? const ResetPasswordPage(initialAccount: '+971501234567')
                : const LoginPage(),
          ),
        );
        final account = find.byType(TextField).first;

        Future<void> switchTo(String tab, TextInputType type) async {
          tester.testTextInput.log.clear();
          await tester.tap(find.text(tab.tr));
          await tester.pumpAndSettle();
          expect(tester.widget<TextField>(account).focusNode!.hasFocus, isTrue);
          _expectKeyboard(tester, type);
        }

        // Switch once before the phone field has ever been focused, then
        // switch back and forth while the keyboard is open.
        await switchTo('auth.emailOtpTab', TextInputType.emailAddress);
        tester.testTextInput.enterText('alex@example.com');
        await tester.pumpAndSettle();
        await switchTo('auth.whatsAppOtpTab', TextInputType.phone);
        tester.testTextInput.enterText('0501234567');
        await tester.pumpAndSettle();
        await switchTo('auth.emailOtpTab', TextInputType.emailAddress);
        expect(
          tester.widget<TextField>(account).controller!.text,
          'alex@example.com',
        );
        await switchTo('auth.whatsAppOtpTab', TextInputType.phone);
        expect(
          tester.widget<TextField>(account).controller!.text,
          '0501234567',
        );
      },
      variant: TargetPlatformVariant({
        TargetPlatform.iOS,
        TargetPlatform.android,
      }),
    );
  }

  testWidgets(
    'login starts with WhatsApp and offers email completion after fallback',
    (tester) async {
      final api = _Api();
      api.respond = (_, _) =>
          Future.error(ApiException('Request failed', code: _preferEmail));
      Get.put(AuthRepository(api));
      Get.put(
        LocaleController(MemoryStore({LocaleController.storageKey: 'en'})),
      );
      final controller = Get.put(LoginController());
      await tester.pumpWidget(
        GetMaterialApp(
          translations: AppTranslations(),
          locale: const Locale('en'),
          home: const LoginPage(),
        ),
      );
      expect(controller.emailAccount.value, isFalse);
      expect(find.text('auth.otpNote'.tr), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('auth.whatsAppOtpTab'.tr)).dx,
        lessThan(tester.getTopLeft(find.text('auth.emailOtpTab'.tr)).dx),
      );
      expect(find.byType(ActionChip), findsNothing);
      controller.accountController.text = '0501234567';
      controller.codeController.text = '123456';
      await controller.sendCode();
      await tester.pumpAndSettle();
      expect(controller.secondsLeft.value, 0);
      expect(find.text('auth.preferEmail'.tr), findsOneWidget);
      expect(controller.emailAccount.value, isFalse);
      expect(controller.accountController.text, '0501234567');
      expect(controller.codeController.text, isEmpty);
      expect(find.text('auth.sendCode'.tr), findsNothing);
      await tester.ensureVisible(
        find.byKey(const ValueKey('verification-use-email')),
      );
      await tester.tap(find.byKey(const ValueKey('verification-use-email')));
      await tester.pumpAndSettle();
      expect(controller.emailAccount.value, isTrue);
      expect(controller.accountController.text, isEmpty);
      expect(controller.codeController.text, isEmpty);
      expect(controller.error.value, isNull);
      expect(controller.accountFocus.hasFocus, isTrue);
      _expectKeyboard(tester, TextInputType.emailAddress);
      final emailInput = find.byType(TextField).first;
      await tester.enterText(emailInput, 'Customer@');
      await tester.pump();
      expect(find.byType(ActionChip), findsNWidgets(4));
      await tester.enterText(emailInput, 'Customer@Gma');
      await tester.pump();
      expect(find.byType(ActionChip), findsOneWidget);
      await tester.ensureVisible(find.text('@gmail.com'));
      await tester.tap(find.text('@gmail.com'));
      await tester.pump();
      expect(controller.accountController.text, 'Customer@gmail.com');
      expect(controller.accountController.selection.baseOffset, 18);
      expect(controller.accountFocus.hasFocus, isTrue);
      expect(find.byType(ActionChip), findsNothing);
      expect(api.writes, hasLength(1));
      api.respond = (_, _) async => {};
      await controller.sendCode();
      await tester.pump();
      expect(api.writes.last.$2['account'], 'Customer@gmail.com');
      expect(controller.status.value, 'auth.emailCodeSent'.tr);
      expect(controller.secondsLeft.value, 60);
      controller.usePhone();
      expect(controller.accountController.text, '0501234567');
      expect(controller.secondsLeft.value, 0);
      await controller.sendCode();
      expect(api.writes, hasLength(2));
      expect(controller.emailRecommended.value, isTrue);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      Get.delete<LoginController>(force: true);
    },
  );

  test('login honors a prefilled email or phone despite the default', () {
    final email = LoginController(initialAccount: ' customer@example.com ');
    final phone = LoginController(initialAccount: '+971501234567');
    expect(email.emailAccount.value, isTrue);
    expect(email.verificationDestination, 'customer@example.com');
    expect(phone.emailAccount.value, isFalse);
    expect(phone.verificationDestination, '+971501234567');
    email.onDelete();
    phone.onDelete();
  });

  for (final passwordLogin in [true, false]) {
    testWidgets(
      'email completion keeps focus during ${passwordLogin ? 'password sign-in' : 'password reset'}',
      (tester) async {
        final api = _Api();
        Get.put(AuthRepository(api));
        Get.put(
          LocaleController(MemoryStore({LocaleController.storageKey: 'en'})),
        );
        final login = Get.put(LoginController());
        await tester.pumpWidget(
          GetMaterialApp(
            translations: AppTranslations(),
            locale: const Locale('en'),
            home: passwordLogin ? const LoginPage() : const ResetPasswordPage(),
          ),
        );
        if (passwordLogin) {
          await tester.ensureVisible(find.text('auth.usePassword'.tr));
          await tester.tap(find.text('auth.usePassword'.tr));
          await tester.pumpAndSettle();
          _expectKeyboard(tester, TextInputType.emailAddress);
        }
        final accountInput = find.byType(TextField).first;
        await tester.enterText(accountInput, 'person@out');
        await tester.pump();
        expect(find.byType(ActionChip), findsOneWidget);
        await tester.tap(find.text('@outlook.com'));
        await tester.pump();
        final field = tester.widget<TextField>(accountInput);
        expect(field.controller!.text, 'person@outlook.com');
        expect(field.focusNode!.hasFocus, isTrue);
        expect(api.writes, isEmpty);
        await tester.pumpWidget(const SizedBox());
        Get.delete<LoginController>(force: true);
        expect(login.isClosed, isTrue);
      },
    );
  }

  testWidgets(
    'registration keeps the delivered email code usable after phone fallback',
    (tester) async {
      final dio = Dio(BaseOptions(baseUrl: 'https://unit-test.invalid'));
      final adapter = _Adapter(200, {
        'success': true,
        'message': 'Phone unavailable. Please use email.',
        'data': {
          'preferEmail': true,
          'whatsappReachable': false,
          'hintEn': 'English hint',
        },
      });
      dio.httpClientAdapter = adapter;
      Get.put(AuthRepository(ApiClient(dio: dio)));
      Get.put(
        LocaleController(MemoryStore({LocaleController.storageKey: 'en'})),
      );
      final controller = Get.put(RegisterController());
      await tester.pumpWidget(
        GetMaterialApp(
          translations: AppTranslations(),
          locale: const Locale('en'),
          home: const RegisterPage(),
        ),
      );
      final emailInput = find.byType(TextField).first;
      await tester.enterText(emailInput, 'customer@163');
      await tester.pump();
      expect(find.byType(ActionChip), findsOneWidget);
      await tester.tap(find.text('@163.com'));
      await tester.pump();
      expect(controller.emailController.text, 'customer@163.com');
      expect(controller.emailFocus.hasFocus, isTrue);
      expect(adapter.paths, isEmpty);
      controller.phoneController.text = '0501234567';
      final result = tester.runAsync(controller.sendCode);
      await result;
      await tester.pumpAndSettle();
      expect(controller.status.value, 'Phone unavailable. Please use email.');
      expect(find.text('reg.checkEmailCode'.tr), findsOneWidget);
      expect(controller.error.value, isNull);
      expect(controller.emailDelivered.value, isTrue);
      expect(controller.secondsLeft.value, greaterThan(0));
      await tester.ensureVisible(
        find.byKey(const ValueKey('verification-use-email')),
      );
      await tester.tap(find.byKey(const ValueKey('verification-use-email')));
      await tester.pumpAndSettle();
      expect(controller.codeFocus.hasFocus, isTrue);
      expect(adapter.paths, ['/api/client/auth/sendRegisterCode']);
      expect(controller.phoneController.text, '0501234567');
      await tester.pumpWidget(const SizedBox());
      Get.delete<RegisterController>(force: true);
    },
  );

  test(
    'registration requires a phone and skips unreachable WhatsApp on resends',
    () async {
      final api = _Api();
      final repository = AuthRepository(api);
      Get.put(repository);
      final register = Get.put(RegisterController());
      register.emailController.text = 'first@example.com';
      await register.sendCode();
      expect(api.writes, isEmpty);
      expect(register.error.value, 'reg.needPhone'.tr);
      await repository.sendRegisterCode(phone: '', email: 'first@example.com');
      expect(api.writes.single.$2, {'email': 'first@example.com'});
      register.emailController.text = 'second@example.com';
      register.phoneController.text = '0501234567';
      api.respond = (_, _) async => {
        'success': true,
        'data': {'preferEmail': true, 'whatsappReachable': false},
      };
      await register.sendCode();
      expect(api.writes.last.$2['phone'], '+971501234567');
      register.emailController.text = 'third@example.com';
      api.respond = (_, _) async => {};
      await register.sendCode();
      expect(api.writes.last.$2, {'email': 'third@example.com'});
      final result = await repository.sendResetCode(account: '+971501234567');
      expect(result.preferEmail, isTrue);
      expect(api.writes, hasLength(3));
    },
  );

  test(
    'reset preserves password and retries using email after delivery failure',
    () async {
      final api = _Api();
      api.respond = (_, _) => Future.error(
        ApiException(
          'Undeliverable',
          data: {
            'data': {'errorCode': _preferEmail},
          },
        ),
      );
      Get.put(AuthRepository(api));
      final controller = Get.put(
        ResetPasswordController(initialAccount: '+971501234567'),
      );
      controller.password.text = 'keep-this-password';
      await controller.sendCode();
      expect(controller.emailAccount.value, isFalse);
      expect(controller.emailRecommended.value, isTrue);
      expect(controller.error.value, isNull);
      expect(controller.status.value, 'auth.preferEmail'.tr);
      expect(controller.secondsLeft.value, 0);
      controller.useEmail();
      expect(controller.accountController.text, isEmpty);
      controller.accountController.text = 'customer@example.com';
      api.respond = (_, _) async => {};
      await controller.sendCode();
      expect(api.writes.last.$2['email'], 'customer@example.com');
      expect(api.writes.last.$2.containsKey('phone'), isFalse);
      expect(controller.password.text, 'keep-this-password');
      expect(controller.status.value, 'auth.emailCodeSent'.tr);
    },
  );

  test(
    'late verification results do not label a new destination as delivered',
    () async {
      final api = _Api();
      final pending = Completer<dynamic>();
      api.respond = (_, _) => pending.future;
      Get.put(AuthRepository(api));
      final controller = Get.put(LoginController());
      controller.usePhone();
      controller.accountController.text = '0501234567';
      final sending = controller.sendCode();
      controller.useEmail();
      controller.accountController.text = 'new@example.com';
      pending.complete({'preferEmail': true});
      await sending;
      expect(controller.status.value, isNull);
      expect(controller.error.value, isNull);
      expect(controller.secondsLeft.value, 0);
      expect(controller.sendingCode.value, isFalse);
    },
  );
}

class _Api extends ApiClient {
  final writes = <(String, Map<String, dynamic>)>[];
  Future<dynamic> Function(String, Map<String, dynamic>) respond = (
    _,
    _,
  ) async => {};

  @override
  Future<dynamic> postEnvelope(String path, Map<String, dynamic> body) =>
      post(path, body);

  @override
  Future<dynamic> post(String path, Map<String, dynamic> body) {
    writes.add((path, Map.of(body)));
    return respond(path, body);
  }
}

class _Adapter implements HttpClientAdapter {
  _Adapter(this.status, this.body);
  final int status;
  final Map<String, dynamic> body;
  String? language;
  final paths = <String>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    language = options.headers['language'] as String?;
    paths.add(options.path);
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
