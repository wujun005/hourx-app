import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hourx_app/core/format/input_digits.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/core/storage/key_value_store.dart';
import 'package:hourx_app/features/auth/auth_phone.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/auth/login_page.dart';
import 'package:hourx_app/features/auth/register_page.dart';
import 'package:hourx_app/features/auth/verification_channel.dart';
import 'package:phone_numbers_parser/phone_numbers_parser.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => Get.testMode = true);
  tearDown(Get.reset);

  test('digit conversion keeps non-digits available for validation', () {
    expect(normalizeDigits('٠١٢٣٤٥٦٧٨٩ ۰۱۲۳۴۵۶۷۸۹'), '0123456789 0123456789');
    expect(normalizeDigits('١٢x٣'), '12x3');
    expect(isValidPhoneInput('+971٠٥٠١٢٣٤٥٦٧'), isTrue);
    expect(isValidPhoneInput('۰۵۰۱۲۳۴۵۶۷'), isTrue);
    expect(isValidPhoneInput('٠٥٠١٢٣x٤٥٦٧'), isFalse);
    expect(normalizeDialedPhone('+971٠٥٠١٢٣٤٥٦٧', '+971'), '+971501234567');
    expect(normalizeDialedPhone('٠٥٠١٢٣x٤٥٦٧', '+971'), '050123x4567');
  });

  test('auth phone parsing keeps local prefixes and recognizes full international numbers', () {
    expect(resolveAuthPhone('91234 56789', IsoCode.IN), '+919123456789');
    expect(resolveAuthPhone('050 123 4567', IsoCode.AE), '+971501234567');
    expect(resolveAuthPhone('0044 7700 900123', IsoCode.AE), '+447700900123');
    expect(splitAuthPhone('+1 416 555 0100')?.region, IsoCode.CA);
    expect(splitAuthPhone('+1 202 555 0100')?.region, IsoCode.US);
  });

  test('pasting a number selects its region and invalidates the previous code request', () async {
    final store = Get.put<KeyValueStore>(MemoryStore());
    final login = Get.put(LoginController());
    login.accountController.text = '050 123 4567';
    final response = Completer<VerificationCodeResult>();
    final send = login.requestCode(
      send: (account) {
        expect(account, '+971501234567');
        return response.future;
      },
      invalidMessage: 'invalid',
      failedMessage: 'failed',
    );
    login.codeController.text = '123456';
    login.accountController.text = '+92 3012345678';
    expect(login.phoneRegion.value, IsoCode.PK);
    expect(login.accountController.text, isNot(contains('+92')));
    expect(login.verificationDestination, '+923012345678');
    expect(login.codeController.text, isEmpty);
    response.complete(const VerificationCodeResult(preferEmail: true));
    await send;
    expect(login.emailRecommended.value, isFalse);
    expect(login.secondsLeft.value, 0);
    expect(store.readString('auth.phoneRegion'), 'PK');
  });

  test('Arabic phone and OTP digits reach login as ASCII', () async {
    Get.put(AuthController(MemoryStore()));
    final repository = Get.put<AuthRepository>(_CaptureAuth());
    final login = Get.put(LoginController());
    login.usePhone();
    login.accountController.text = '+971٠٥٠١٢٣٤٥٦٧';
    login.codeController.text = '١٢٣٤٥٦';
    await login.submitCode();
    final capture = repository as _CaptureAuth;
    expect(capture.account, '+971501234567');
    expect(capture.code, '123456');
    expect(capture.calls, 1);

    login.codeController.text = '١٢x٤٥٦';
    await login.submitCode();
    expect(capture.calls, 1);
    expect(login.error.value, 'auth.needCode');
    login.codeController.text = '١٢٣٤٥٦';
    login.accountController.text = '٠٥٠١٢٣x٤٥٦٧';
    await login.submitCode();
    expect(capture.calls, 1);
    expect(login.error.value, 'reg.needPhone');
  });

  test('email and password text are never digit-normalized', () async {
    Get.put(AuthController(MemoryStore()));
    final capture = Get.put<AuthRepository>(_CaptureAuth()) as _CaptureAuth;
    final login = Get.put(LoginController());
    login.accountController.text = 'user٠١@example.com';
    login.passwordController.text = 'كلمة٠١٢٣٤٥';
    await login.submit();
    expect(capture.account, 'user٠١@example.com');
    expect(capture.password, 'كلمة٠١٢٣٤٥');
  });

  test('registration normalizes Persian OTP and phone but rejects invalid characters', () async {
    Get.put(AuthController(MemoryStore()));
    final capture = Get.put<AuthRepository>(_CaptureAuth()) as _CaptureAuth;
    final register = Get.put(RegisterController());
    register.phoneController.text = '+971٠٥٠١٢٣٤٥٦٧';
    register.emailController.text = 'user٠١@example.com';
    register.passwordController.text = 'كلمة٠١٢٣٤٥';
    register.codeController.text = '۱۲۳۴۵۶';
    await register.submit();
    expect(capture.registration!.phone, '+971501234567');
    expect(capture.registration!.code, '123456');
    expect(capture.registration!.email, 'user٠١@example.com');
    expect(capture.registration!.password, 'كلمة٠١٢٣٤٥');
    expect(capture.calls, 1);

    register.phoneController.text = '٠٥٠١٢٣x٤٥٦٧';
    await register.submit();
    expect(capture.calls, 1);
    register.phoneController.text = '٠٥٠١٢٣٤٥٦٧';
    register.codeController.text = '١٢x٤٥٦';
    await register.submit();
    expect(capture.calls, 1);
  });
}

class _CaptureAuth extends AuthRepository {
  _CaptureAuth() : super(ApiClient());
  String? account;
  String? code;
  String? password;
  RegisterRequest? registration;
  var calls = 0;

  @override
  Future<Session> loginByCode({
    required String account,
    required String code,
  }) async {
    calls++;
    this.account = account;
    this.code = code;
    throw ApiException('test response');
  }

  @override
  Future<Session> login({
    required String account,
    required String password,
  }) async {
    calls++;
    this.account = account;
    this.password = password;
    throw ApiException('test response');
  }

  @override
  Future<Session> register(RegisterRequest request) async {
    calls++;
    registration = request;
    throw ApiException('test response');
  }
}
