import 'dart:async';
import 'dart:convert';

import 'package:get/get.dart';
import 'package:hourx_app/app/routes/app_routes.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/core/format/input_digits.dart';
import 'package:hourx_app/core/storage/key_value_store.dart';
import 'package:hourx_app/features/auth/referral.dart';
import 'package:hourx_app/features/auth/verification_channel.dart';

class Session {
  const Session({
    required this.token,
    required this.account,
    this.expiresAtMs,
    this.userId,
    this.username,
    this.tokenType,
  });

  final String token;
  final String account;
  final int? expiresAtMs;
  final String? userId;
  final String? username;
  final String? tokenType;

  bool get isActive {
    if (token.trim().isEmpty) return false;
    final expiresAt = expiresAtMs;
    if (expiresAt == null) return true;
    return DateTime.now().millisecondsSinceEpoch < expiresAt;
  }

  String get displayName {
    final name = username?.trim();
    if (name != null && name.isNotEmpty) return name;
    return account;
  }

  Map<String, dynamic> toJson() => {
    'token': token,
    'account': account,
    'expiresAtMs': expiresAtMs,
    'userId': userId,
    'username': username,
    'tokenType': tokenType,
  };

  static Session? tryParse(Map<String, dynamic> json) {
    final token = json['token']?.toString() ?? '';
    if (token.isEmpty) return null;
    return Session(
      token: token,
      account: json['account']?.toString() ?? '',
      expiresAtMs: _asInt(json['expiresAtMs']),
      userId: _optional(json['userId']),
      username: _optional(json['username']),
      tokenType: _optional(json['tokenType']),
    );
  }

  static Session? fromLogin(dynamic payload, {required String account}) {
    final map = _asMap(payload);
    if (map == null) return null;
    final nested = _asMap(map['data']);
    final hasToken = map['token'] != null || map['accessToken'] != null;
    final source = !hasToken && nested != null ? nested : map;
    final token = (source['token'] ?? source['accessToken'])?.toString() ?? '';
    if (token.isEmpty) return null;
    return Session(
      token: token,
      account: account,
      expiresAtMs: _expiresAt(source['expiresIn']),
      userId: _optional(source['userId']),
      username: _optional(source['username']),
      tokenType: _optional(source['tokenType']),
    );
  }
}

class RegisterRequest {
  const RegisterRequest({
    required this.phone,
    required this.email,
    required this.password,
    required this.code,
  });

  final String phone;
  final String email;
  final String password;
  final String code;
}

class AuthRepository {
  AuthRepository(this._client);

  final ApiClient _client;
  final _unreachablePhones = <String>{};

  Future<Session> login({
    required String account,
    required String password,
  }) async {
    final data = await _client.post('/api/client/auth/login', {
      'account': account,
      'password': password,
      'username': account,
      'phoneOrEmail': account,
    });
    final session = Session.fromLogin(data, account: account);
    if (session == null) {
      throw ApiException('auth.failed'.tr);
    }
    return session;
  }

  Future<VerificationCodeResult> sendLoginCode({required String account}) {
    return _sendAccountCode(account, {
      'account': account,
      'phoneOrEmail': account,
    });
  }

  Future<Session> loginByCode({
    required String account,
    required String code,
  }) async {
    final data = await _client.post('/api/client/auth/loginByVerifyCode', {
      'account': account,
      'phoneOrEmail': account,
      'code': code,
      'verifyCode': code,
    });
    final session = Session.fromLogin(data, account: account);
    if (session == null) {
      throw ApiException('auth.failed'.tr);
    }
    return session;
  }

  Future<VerificationCodeResult> sendRegisterCode({
    required String phone,
    required String email,
  }) async {
    final skipPhone = _unreachablePhones.contains(phone);
    try {
      final payload = await _client.postEnvelope(
        '/api/client/auth/sendRegisterCode',
        {if (phone.isNotEmpty && !skipPhone) 'phone': phone, 'email': email},
      );
      final result = VerificationCodeResult.fromPayload(payload);
      if (result.preferEmail &&
          result.whatsappReachable == false &&
          phone.isNotEmpty) {
        _unreachablePhones.add(phone);
      }
      return skipPhone
          ? const VerificationCodeResult(
              preferEmail: true,
              whatsappReachable: false,
            )
          : result;
    } on ApiException catch (exception) {
      if (phone.isNotEmpty && isEmailVerificationRecommended(exception)) {
        _unreachablePhones.add(phone);
      }
      rethrow;
    }
  }

  Future<Session> register(RegisterRequest request) async {
    final data = await _client.post('/api/client/auth/registerByEmailPhone', {
      if (request.phone.isNotEmpty) 'phone': request.phone,
      'email': request.email,
      'password': request.password,
      'code': request.code,
      'smsCode': request.code,
      'verifyCode': request.code,
    });
    final session = Session.fromLogin(data, account: request.email);
    if (session == null) {
      throw ApiException('reg.failed'.tr);
    }
    return session;
  }

  Future<void> changePassword({
    required String account,
    required String oldPassword,
    required String newPassword,
  }) {
    return _client.post('/api/client/auth/changePasswordByOld', {
      'account': account,
      'oldPassword': oldPassword,
      'newPassword': newPassword,
    });
  }

  Future<VerificationCodeResult> sendResetCode({required String account}) {
    return _sendAccountCode(account, {
      'account': account,
      'phoneOrEmail': account,
      if (account.contains('@')) 'email': account else 'phone': account,
    });
  }

  Future<VerificationCodeResult> _sendAccountCode(
    String account,
    Map<String, dynamic> request,
  ) async {
    final phone = !account.contains('@');
    if (phone && _unreachablePhones.contains(account)) {
      return const VerificationCodeResult(
        preferEmail: true,
        whatsappReachable: false,
      );
    }
    try {
      final payload = await _client.postEnvelope(
        '/api/client/auth/sendCode',
        request,
      );
      final result = VerificationCodeResult.fromPayload(payload);
      if (phone && result.preferEmail) _unreachablePhones.add(account);
      return result;
    } on ApiException catch (exception) {
      if (phone && isEmailVerificationRecommended(exception)) {
        _unreachablePhones.add(account);
      }
      rethrow;
    }
  }

  Future<void> resetPassword({
    required String account,
    required String code,
    required String newPassword,
  }) {
    if (account.contains('@')) {
      return _client.post('/api/client/auth/reset-password-by-email', {
        'email': account,
        'verifyCode': code,
        'newPassword': newPassword,
      });
    }
    return _client.post('/api/client/auth/reset-password', {
      'phone': account,
      'verifyCode': code,
      'newPassword': newPassword,
    });
  }
}

String normalizeDialedPhone(String value, String dialCode) {
  final normalized = normalizeDigits(value).trim();
  if (!RegExp(r'^\+?[\d\s()-]+$').hasMatch(normalized)) return normalized;
  final digits = normalized.replaceAll(RegExp(r'\D'), '');
  final country = normalizeDigits(dialCode).replaceAll(RegExp(r'\D'), '');
  final hasCountry = digits.startsWith(country);
  if (normalized.startsWith('+') && !hasCountry) return '+$digits';
  final national = hasCountry ? digits.substring(country.length) : digits;
  return '+$country${national.replaceFirst(RegExp(r'^0+'), '')}';
}

Future<bool>? _loginAttempt;

Future<bool> ensureLogin() {
  if (Get.find<AuthController>().isLoggedIn) return Future.value(true);
  return _loginAttempt ??= _showLogin();
}

Future<bool> _showLogin() async {
  try {
    await Get.toNamed(AppRoutes.login);
    return Get.find<AuthController>().isLoggedIn;
  } finally {
    _loginAttempt = null;
  }
}

class AuthController extends GetxController {
  AuthController(this._store);

  final KeyValueStore _store;
  final session = Rxn<Session>();
  var _revision = 0;
  Timer? _expiryTimer;
  Future<void> _pendingWrite = Future.value();

  int get revision => _revision;

  String? get sessionIdentity {
    final current = session.value;
    if (current == null || !current.isActive) return null;
    final id = current.userId?.trim();
    if (id != null && id.isNotEmpty) return 'id:$id';
    return 'account:${current.account.trim().toLowerCase()}';
  }

  static const storageKey = 'auth.session';

  bool get isLoggedIn => session.value?.isActive == true;

  @override
  void onInit() {
    super.onInit();
    final raw = _store.readString(storageKey);
    if (raw == null) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        unawaited(_persistSession(null).catchError((_) {}));
        return;
      }
      final parsed = Session.tryParse(decoded.cast<String, dynamic>());
      if (parsed != null && parsed.isActive) {
        session.value = parsed;
        _scheduleExpiry(parsed);
      } else {
        unawaited(_persistSession(null).catchError((_) {}));
      }
    } catch (_) {
      unawaited(_persistSession(null).catchError((_) {}));
    }
  }

  Future<void> adopt(Session next) async {
    if (!next.isActive) throw ApiException('auth.failed'.tr);
    // Persist first: a storage failure must not appear as a successful login.
    final stamp = ++_revision;
    await _persistSession(jsonEncode(next.toJson()));
    if (stamp != _revision || isClosed) throw ApiException('auth.failed'.tr);
    if (Get.isRegistered<ReferralDraft>()) ReferralDraft.current.clear();
    session.value = next;
    _scheduleExpiry(next);
  }

  Future<void> logout() async {
    _expiryTimer?.cancel();
    _revision++;
    if (Get.isRegistered<ReferralDraft>()) ReferralDraft.current.clear();
    session.value = null;
    await _persistSession(null);
  }

  Future<void> _persistSession(String? value) {
    final task = _pendingWrite
        .catchError((_) {})
        .then((_) => _store.writeString(storageKey, value));
    _pendingWrite = task;
    return task;
  }

  void _scheduleExpiry(Session current) {
    _expiryTimer?.cancel();
    final expiry = current.expiresAtMs;
    if (expiry == null) return;
    final stamp = _revision;
    _expiryTimer = Timer(
      Duration(milliseconds: expiry - DateTime.now().millisecondsSinceEpoch),
      () {
        if (stamp == _revision) unawaited(logout().catchError((_) {}));
      },
    );
  }

  @override
  void onClose() {
    _expiryTimer?.cancel();
    super.onClose();
  }
}

int? _asInt(dynamic value) {
  if (value is num) return value.toInt();
  if (value == null) return null;
  return int.tryParse(value.toString());
}

String? _optional(dynamic value) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}

Map<String, dynamic>? _asMap(dynamic value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return value.cast<String, dynamic>();
  return null;
}

int? _expiresAt(dynamic raw) {
  final value = _asInt(raw);
  if (value == null) return null;
  // The shared client contract uses a duration in milliseconds, as the H5
  // saveClientToken implementation does; it is not OAuth-style seconds.
  return DateTime.now().millisecondsSinceEpoch + value;
}
